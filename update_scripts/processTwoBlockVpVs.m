%% processTwoBlockVpVs.m
% -------------------------------------------------------------------------
% UNFINISHED
% -------------------------------------------------------------------------
% Load a multi-file active acoustic experiment, attach manual block / setup
% changes, and estimate Vp / Vs for each acquisition sequence.
%
% The workflow mirrors the folder discovery style used in
% checkAcousticPositions and uses the shared geometry / processing code
% already present in this repository:
%   - load_header
%   - load_data
%   - read_acoustic_params
%   - AllPairsOppositePlattens
%   - AIC
%
% Expected use:
%   1) Put the raw `.json` / `.bin` files in `Data/Raw`
%   2) Point the script to the two Excel setup files
%   3) Manually define when the tested block changes
%   4) Manually define when coarse gain / excitation frequency change
%   5) Run the script
%
% Outputs are written to `Data/Processed`:
%   - vpvs_sequence_summary.csv
%   - vpvs_pair_results.csv
%   - vpvs_file_manifest.csv
%   - vpvs_results.mat
% -------------------------------------------------------------------------

%% Initialization
close all
clearvars
clc

scriptPath = matlab.desktop.editor.getActiveFilename;
scriptFolder = fileparts(scriptPath);

experimentDirectory = findParentWithFolders(scriptFolder, ["Data","Figures","Setup","Scripts"]);
repoRoot = findParentWithFolders(scriptFolder, ["src"]);

addpath(genpath(fullfile(repoRoot, "src")));

dataDirectory = fullfile(experimentDirectory, "Data");
rawDataDirectory = fullfile(dataDirectory, "Raw");
processedDataDirectory = fullfile(dataDirectory, "Processed");
setupDirectory = fullfile(experimentDirectory, "Setup");

if ~isfolder(processedDataDirectory)
    mkdir(processedDataDirectory);
end

%% User inputs

% Setup files used to reconstruct transducer coordinates from the plattens.
config.localPositionsFilename = "plattens_local_map.xlsx";
config.plattenLocationsFilename = "platten_locations.xlsx";

% Optional raw file filter. Keep "*" to process every JSON/BIN pair.
config.filePattern = "*";

% Manual block timeline.
% Use either `startFile` or `startSequence` for each segment.
% Labels are copied into the outputs so you can separate the two tested
% blocks afterward.
config.blockSegments = [
    struct("startFile", 1, "label", "Block_1")
    struct("startFile", 2, "label", "Block_2")
];

% Manual active-acoustic settings timeline.
% Fill values when they changed manually during the experiment.
% Leave a value as NaN to keep the value read from the JSON header.
config.settingSegments = [
    struct("startFile", 1, "coarseGain_dB", NaN, "excitationFrequency_Hz", NaN)
];

% Processing parameters.
config.endnoise = 1000;
config.filterOrder = 4;
config.filterLowFactor = 0.60;
config.filterHighFactor = 1.40;
config.minLowCutoff_Hz = 2e5;
config.maxHighFractionNyquist = 0.95;
config.strengthThresholdFraction = 0.20;
config.maxSequencesPerFile = inf;

%% Resolve setup files

localPositionsPath = fullfile(setupDirectory, config.localPositionsFilename);
plattenLocationsPath = fullfile(setupDirectory, config.plattenLocationsFilename);

assert(isfile(localPositionsPath), "Local positions file not found: %s", localPositionsPath);
assert(isfile(plattenLocationsPath), "Platten locations file not found: %s", plattenLocationsPath);

%% Load all acoustic files

[fileManifest, signals, sequenceMap] = loadAcousticExperiment( ...
    rawDataDirectory, ...
    config.filePattern, ...
    localPositionsPath, ...
    plattenLocationsPath, ...
    config.maxSequencesPerFile);

assert(~isempty(fileManifest), "No JSON/BIN file pair was found in %s.", rawDataDirectory);
assert(size(signals, 1) == height(sequenceMap), ...
    "Loaded signal count and sequence map length are inconsistent.");

%% Attach manual block / settings information

fileManifest.BlockLabel = applyTimelineToFiles(fileManifest, config.blockSegments, "label", "Unassigned");
fileManifest.ManualCoarseGain_dB = applyTimelineToFiles(fileManifest, config.settingSegments, "coarseGain_dB", NaN);
fileManifest.ManualExcitationFrequency_Hz = applyTimelineToFiles(fileManifest, config.settingSegments, "excitationFrequency_Hz", NaN);

fileManifest.ActiveCoarseGain_dB = fileManifest.HeaderCoarseGain_dB;
useManualGain = ~isnan(fileManifest.ManualCoarseGain_dB);
fileManifest.ActiveCoarseGain_dB(useManualGain) = fileManifest.ManualCoarseGain_dB(useManualGain);

fileManifest.ActiveExcitationFrequency_Hz = fileManifest.HeaderExcitationFrequency_Hz;
useManualFrequency = ~isnan(fileManifest.ManualExcitationFrequency_Hz);
fileManifest.ActiveExcitationFrequency_Hz(useManualFrequency) = fileManifest.ManualExcitationFrequency_Hz(useManualFrequency);

sequenceMap = outerjoin( ...
    sequenceMap, ...
    fileManifest(:, ["FileIndex","BlockLabel","ActiveCoarseGain_dB","ActiveExcitationFrequency_Hz"]), ...
    "Keys", "FileIndex", ...
    "MergeKeys", true, ...
    "Type", "left");

sequenceMap = sortrows(sequenceMap, "GlobalSequence");

%% Estimate Vp / Vs

[sequenceSummary, pairResults] = estimateVpVs(signals, fileManifest, sequenceMap, config);

%% Save outputs

fileManifestCsv = removevars(fileManifest, ["JsonHeader","Transducers","Plattens","Block"]);
writetable(fileManifestCsv, fullfile(processedDataDirectory, "vpvs_file_manifest.csv"));
writetable(sequenceSummary, fullfile(processedDataDirectory, "vpvs_sequence_summary.csv"));
writetable(pairResults, fullfile(processedDataDirectory, "vpvs_pair_results.csv"));

results = struct();
results.config = config;
results.fileManifest = fileManifest;
results.sequenceMap = sequenceMap;
results.sequenceSummary = sequenceSummary;
results.pairResults = pairResults;

save(fullfile(processedDataDirectory, "vpvs_results.mat"), "results", "-v7.3");

%% Quick plots

figure("Name", "Vp / Vs by sequence", "Color", "w");
tiledlayout(2,1)

nexttile
plot(sequenceSummary.GlobalSequence, sequenceSummary.VpMedian_mps, ".-")
xlabel("Global sequence")
ylabel("Vp median (m/s)")
grid on

nexttile
plot(sequenceSummary.GlobalSequence, sequenceSummary.VsMedian_mps, ".-")
xlabel("Global sequence")
ylabel("Vs median (m/s)")
grid on

disp("Processing complete.")
disp("Outputs written to: " + processedDataDirectory)

%% Local functions

function [fileManifest, signals, sequenceMap] = loadAcousticExperiment(rawDataDirectory, filePattern, localPositionsPath, plattenLocationsPath, maxSequencesPerFile)

jsonFiles = dir(fullfile(rawDataDirectory, filePattern + ".json"));
assert(~isempty(jsonFiles), "No JSON file matched %s in %s.", filePattern, rawDataDirectory);

jsonNames = string({jsonFiles.name}');
[jsonNames, order] = sort(jsonNames);
jsonFiles = jsonFiles(order);

signals = [];
manifestRows = table();
sequenceRows = table();
globalSequenceOffset = 0;

for iFile = 1:numel(jsonFiles)
    jsonPath = fullfile(jsonFiles(iFile).folder, jsonFiles(iFile).name);
    [~, fileStem] = fileparts(jsonPath);
    binPath = fullfile(jsonFiles(iFile).folder, fileStem + ".bin");

    if ~isfile(binPath)
        warning("Skipping %s because the matching BIN file was not found.", jsonFiles(iFile).name);
        continue
    end

    [jsonhdr, myTransducers, myPlattens, myBlock] = load_header( ...
        jsonPath, ...
        "localPositionsFile", localPositionsPath, ...
        "plattenLocationsFile", plattenLocationsPath);

    [np, ns, nr, Fs, Fn, ~, dt, ~] = read_acoustic_params(jsonhdr.ActiveAcousticInfos);
    dataThisFile = loadAllSequencesFromBin(binPath, ns, nr, maxSequencesPerFile);
    nSeqThisFile = size(dataThisFile, 1);

    if nSeqThisFile == 0
        warning("Skipping %s because no acoustic sequence could be loaded.", fileStem);
        continue
    end

    headerExcitationFrequency_Hz = readHeaderExcitationFrequency(jsonhdr);
    headerCoarseGain_dB = readHeaderCoarseGain(jsonhdr);
    acquisitionTime = readHeaderAcquisitionTime(jsonhdr);

    sequenceStart = globalSequenceOffset + 1;
    sequenceEnd = globalSequenceOffset + nSeqThisFile;

    manifestRow = table( ...
        iFile, ...
        string(fileStem), ...
        string(jsonPath), ...
        string(binPath), ...
        sequenceStart, ...
        sequenceEnd, ...
        nSeqThisFile, ...
        np, ...
        ns, ...
        nr, ...
        Fs, ...
        Fn, ...
        dt, ...
        headerExcitationFrequency_Hz, ...
        headerCoarseGain_dB, ...
        acquisitionTime, ...
        {jsonhdr}, ...
        {myTransducers}, ...
        {myPlattens}, ...
        {myBlock}, ...
        'VariableNames', [ ...
            "FileIndex", "FileStem", "JsonPath", "BinPath", ...
            "GlobalSequenceStart", "GlobalSequenceEnd", "NumSequences", ...
            "NumPoints", "NumSources", "NumReceivers", ...
            "SamplingFrequency_Hz", "NyquistFrequency_Hz", "dt_s", ...
            "HeaderExcitationFrequency_Hz", "HeaderCoarseGain_dB", ...
            "AcquisitionTime", "JsonHeader", "Transducers", "Plattens", "Block"]);

    manifestRows = [manifestRows; manifestRow]; %#ok<AGROW>

    localSequence = (1:nSeqThisFile)';
    globalSequence = (sequenceStart:sequenceEnd)';
    sequenceRow = table( ...
        globalSequence, ...
        repmat(iFile, nSeqThisFile, 1), ...
        repmat(string(fileStem), nSeqThisFile, 1), ...
        localSequence, ...
        'VariableNames', ["GlobalSequence","FileIndex","FileStem","LocalSequence"]);

    sequenceRows = [sequenceRows; sequenceRow]; %#ok<AGROW>
    signals = [signals; dataThisFile]; %#ok<AGROW>
    globalSequenceOffset = sequenceEnd;
end

fileManifest = manifestRows;
sequenceMap = sequenceRows;

end

function dataAll = loadAllSequencesFromBin(binPath, ns, nr, maxSequencesPerFile)

dataAll = [];
isequence = 1;

while isequence <= maxSequencesPerFile
    [dataOne, success] = safeLoadSequence(binPath, isequence, 1:ns, 1:nr);
    if ~success
        break
    end

    dataAll = [dataAll; dataOne]; %#ok<AGROW>
    isequence = isequence + 1;
end

end

function [dataout, success] = safeLoadSequence(filename, sequence, sources, receivers)

dataout = [];
success = false;

try
    outputText = evalc('dataout = load_data(filename, sequence, sources, receivers);');
    if ~contains(outputText, 'trying to read non-existent sequences') && ~isempty(dataout)
        success = true;
    end
catch
    success = false;
end

end

function values = applyTimelineToFiles(fileManifest, segments, fieldName, defaultValue)

nFiles = height(fileManifest);
values = repmat(defaultValue, nFiles, 1);

if isempty(segments)
    return
end

segmentStarts = zeros(numel(segments), 1);
for iSegment = 1:numel(segments)
    segment = segments(iSegment);
    if isfield(segment, "startFile") && ~isempty(segment.startFile) && ~isnan(segment.startFile)
        segmentStarts(iSegment) = double(segment.startFile);
    elseif isfield(segment, "startSequence") && ~isempty(segment.startSequence) && ~isnan(segment.startSequence)
        firstFile = find(fileManifest.GlobalSequenceEnd >= double(segment.startSequence), 1, "first");
        assert(~isempty(firstFile), "Timeline startSequence %g is outside the loaded data.", double(segment.startSequence));
        segmentStarts(iSegment) = firstFile;
    else
        error("Each timeline segment must define startFile or startSequence.");
    end
end

[segmentStarts, order] = sort(segmentStarts);
segments = segments(order);

for iSegment = 1:numel(segments)
    firstFile = segmentStarts(iSegment);
    if iSegment < numel(segments)
        lastFile = segmentStarts(iSegment + 1) - 1;
    else
        lastFile = nFiles;
    end

    assert(firstFile >= 1 && firstFile <= nFiles, ...
        "Timeline start file %d is outside the loaded data.", firstFile);

    if strcmp(fieldName, "label")
        values(firstFile:lastFile) = string(segments(iSegment).(fieldName));
    else
        values(firstFile:lastFile) = double(segments(iSegment).(fieldName));
    end
end

end

function [sequenceSummary, pairResults] = estimateVpVs(signals, fileManifest, sequenceMap, config)

pairRows = table();
summaryRows = table();

for iFile = 1:height(fileManifest)
    fileRows = sequenceMap.FileIndex == fileManifest.FileIndex(iFile);
    fileSequenceMap = sequenceMap(fileRows, :);
    globalIdx = fileSequenceMap.GlobalSequence;

    dataFile = signals(globalIdx, :, :, :);
    myTransducers = fileManifest.Transducers{iFile};
    myPlattens = fileManifest.Plattens{iFile};
    dt = fileManifest.dt_s(iFile);
    Fs = fileManifest.SamplingFrequency_Hz(iFile);
    Fn = fileManifest.NyquistFrequency_Hz(iFile);
    excitationFrequency_Hz = fileManifest.ActiveExcitationFrequency_Hz(iFile);

    if isfinite(excitationFrequency_Hz) && excitationFrequency_Hz > 0
        lowCutoff = max(config.minLowCutoff_Hz, config.filterLowFactor * excitationFrequency_Hz);
        highCutoff = min(config.maxHighFractionNyquist * Fn, config.filterHighFactor * excitationFrequency_Hz);
        if lowCutoff < highCutoff
            dataFile = bandpassFilter(dataFile, Fs, lowCutoff, highCutoff, config.filterOrder);
        end
    end

    oppSR = AllPairsOppositePlattens(myTransducers, myPlattens);
    pairMap = oppSR.SRmap;
    waveType = string(cellstr(oppSR.wave_type));
    waveFamily = extractBetween(waveType + " ", 1, 1);
    distances = oppSR.distances;
    directions = oppSR.directions;

    for iSeq = 1:size(dataFile, 1)
        globalSequence = fileSequenceMap.GlobalSequence(iSeq);
        localSequence = fileSequenceMap.LocalSequence(iSeq);

        keepMask = false(oppSR.n_pairs, 1);
        arrivalIndex = nan(oppSR.n_pairs, 1);
        arrivalTime_us = nan(oppSR.n_pairs, 1);
        velocity_mps = nan(oppSR.n_pairs, 1);
        pairStrength = nan(oppSR.n_pairs, 1);

        for iPair = 1:oppSR.n_pairs
            signal = squeeze(dataFile(iSeq, :, pairMap(iPair,1), pairMap(iPair,2)));
            iStart = min(config.endnoise, numel(signal));
            pairStrength(iPair) = norm(signal(iStart:end), 2);
        end

        maxStrength = max(pairStrength(isfinite(pairStrength)));
        if isempty(maxStrength)
            maxStrength = nan;
        end
        strengthThreshold = config.strengthThresholdFraction * maxStrength;
        keepMask = pairStrength >= strengthThreshold;

        for iPair = 1:oppSR.n_pairs
            if ~keepMask(iPair)
                continue
            end

            signal = squeeze(dataFile(iSeq, :, pairMap(iPair,1), pairMap(iPair,2)));
            idx = pickFirstArrivalAIC(signal, config.endnoise);

            if isnan(idx) || idx <= 1
                continue
            end

            travelTime = (idx - 1) * dt;
            if travelTime <= 0
                continue
            end

            arrivalIndex(iPair) = idx;
            arrivalTime_us(iPair) = travelTime * 1e6;
            velocity_mps(iPair) = distances(iPair) / travelTime;
        end

        isP = waveFamily == "P";
        isS = waveFamily == "S";

        summaryRow = table( ...
            globalSequence, ...
            fileManifest.FileIndex(iFile), ...
            fileManifest.FileStem(iFile), ...
            localSequence, ...
            fileManifest.BlockLabel(iFile), ...
            fileManifest.ActiveCoarseGain_dB(iFile), ...
            fileManifest.ActiveExcitationFrequency_Hz(iFile), ...
            median(velocity_mps(isP & keepMask), "omitnan"), ...
            median(velocity_mps(isS & keepMask), "omitnan"), ...
            sum(isfinite(velocity_mps(isP & keepMask))), ...
            sum(isfinite(velocity_mps(isS & keepMask))), ...
            'VariableNames', [ ...
                "GlobalSequence","FileIndex","FileStem","LocalSequence","BlockLabel", ...
                "CoarseGain_dB","ExcitationFrequency_Hz", ...
                "VpMedian_mps","VsMedian_mps","NumValidPpairs","NumValidSpairs"]);

        summaryRows = [summaryRows; summaryRow]; %#ok<AGROW>

        pairRow = table( ...
            repmat(globalSequence, oppSR.n_pairs, 1), ...
            repmat(fileManifest.FileIndex(iFile), oppSR.n_pairs, 1), ...
            repmat(fileManifest.FileStem(iFile), oppSR.n_pairs, 1), ...
            repmat(localSequence, oppSR.n_pairs, 1), ...
            repmat(fileManifest.BlockLabel(iFile), oppSR.n_pairs, 1), ...
            repmat(fileManifest.ActiveCoarseGain_dB(iFile), oppSR.n_pairs, 1), ...
            repmat(fileManifest.ActiveExcitationFrequency_Hz(iFile), oppSR.n_pairs, 1), ...
            (1:oppSR.n_pairs)', ...
            pairMap(:,1), ...
            pairMap(:,2), ...
            waveType, ...
            waveFamily, ...
            distances, ...
            directions(:,1), ...
            directions(:,2), ...
            directions(:,3), ...
            pairStrength, ...
            keepMask, ...
            arrivalIndex, ...
            arrivalTime_us, ...
            velocity_mps, ...
            'VariableNames', [ ...
                "GlobalSequence","FileIndex","FileStem","LocalSequence","BlockLabel", ...
                "CoarseGain_dB","ExcitationFrequency_Hz", ...
                "PairIndex","SourceIndex","ReceiverIndex","WaveType","WaveFamily", ...
                "Distance_m","DirX","DirY","DirZ","SignalStrength","KeepPair", ...
                "ArrivalIndex","ArrivalTime_us","Velocity_mps"]);

        pairRows = [pairRows; pairRow]; %#ok<AGROW>
    end
end

sequenceSummary = summaryRows;
pairResults = pairRows;

end

function idx = pickFirstArrivalAIC(signal, endnoise)

idx = nan;

if numel(signal) <= endnoise + 20
    return
end

aic = AIC(signal(:));
searchAic = aic(endnoise:end-10);

if isempty(searchAic) || all(~isfinite(searchAic))
    return
end

[~, localIdx] = min(searchAic);
idx = endnoise + localIdx - 1;

end

function freqHz = readHeaderExcitationFrequency(jsonhdr)

freqHz = getNestedNumericValue(jsonhdr, { ...
    "ActiveAcousticInfos.ExcitationFrequency_kHz_", ...
    "ActiveAcousticInfos.ExcitationFrequency_Hz_", ...
    "Active acoustic infos.Excitation frequency [kHz]", ...
    "Active acoustic infos.Excitation frequency [Hz]"});

if isnan(freqHz)
    freqHz = searchStructForNumericField(jsonhdr, ["excitation","frequency"]);
end

if isnan(freqHz)
    return
end

if freqHz < 1e4
    freqHz = freqHz * 1e3;
end

end

function coarseGain_dB = readHeaderCoarseGain(jsonhdr)

coarseGain_dB = getNestedNumericValue(jsonhdr, { ...
    "ActiveAcousticInfos.CoarseGain_dB_", ...
    "ActiveAcousticInfos.CoarseGain", ...
    "Active acoustic infos.Coarse gain [dB]"});

if isnan(coarseGain_dB)
    coarseGain_dB = searchStructForNumericField(jsonhdr, ["coarse","gain"]);
end

end

function acqTime = readHeaderAcquisitionTime(jsonhdr)

acqTime = NaT;

try
    if isfield(jsonhdr, "TestInfos") && isfield(jsonhdr.TestInfos, "Date_Time")
        acqTime = datetime(jsonhdr.TestInfos.Date_Time, "InputFormat", "yyyy-MM-dd;HH:mm:ss");
    end
catch
    acqTime = NaT;
end

end

function value = getNestedNumericValue(s, candidatePaths)

value = nan;

for iPath = 1:numel(candidatePaths)
    tokens = split(candidatePaths{iPath}, ".");
    current = s;
    found = true;

    for iTok = 1:numel(tokens)
        token = matlab.lang.makeValidName(tokens{iTok});
        if isstruct(current) && isfield(current, token)
            current = current.(token);
        else
            found = false;
            break
        end
    end

    if found && isnumeric(current) && isscalar(current) && isfinite(current)
        value = double(current);
        return
    end
end

end

function value = searchStructForNumericField(s, requiredTokens)

value = nan;

if ~isstruct(s)
    return
end

fieldNames = fieldnames(s);
for iField = 1:numel(fieldNames)
    fieldName = fieldNames{iField};
    fieldValue = s.(fieldName);
    normalized = lower(regexprep(fieldName, "[^a-z0-9]", ""));
    hasAllTokens = all(contains(normalized, lower(regexprep(requiredTokens, "[^a-z0-9]", ""))));

    if hasAllTokens && isnumeric(fieldValue) && isscalar(fieldValue) && isfinite(fieldValue)
        value = double(fieldValue);
        return
    end

    if isstruct(fieldValue)
        value = searchStructForNumericField(fieldValue, requiredTokens);
        if ~isnan(value)
            return
        end
    end
end

end

function parentDir = findParentWithFolders(startDir, requiredFolderNames)

requiredFolderNames = string(requiredFolderNames(:));
currentDir = string(startDir);

while true
    hasAll = true;
    for iFolder = 1:numel(requiredFolderNames)
        if ~isfolder(fullfile(currentDir, requiredFolderNames(iFolder)))
            hasAll = false;
            break
        end
    end

    if hasAll
        parentDir = char(currentDir);
        return
    end

    nextDir = string(fileparts(currentDir));
    if nextDir == currentDir
        error("Could not find a parent directory containing: %s", strjoin(requiredFolderNames, ", "));
    end

    currentDir = nextDir;
end

end
