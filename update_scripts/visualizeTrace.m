%% visualizeTrace.m
% -----------------------------------------------------------------------------
% GEL - EPFL - 2026
%
% Purpose
%   This script loads active acoustic data and opens an interactive viewer
%   showing source-distance trace maps for the raw and filtered signals.
%
% Use this viewer for the standard geometry-aware inspection of one active
% source at a time. It is the only viewer in this group that also includes
% the optional single-trace synthetic Ricker-arrival example.
%
% Workflow
%   1) Locate the experiment folders and shared source code
%   2) Load all active acoustic sequences from Data/Raw
%   3) Read the active source / receiver configuration from the metadata
%   4) Open an interactive viewer for one selected acquisition sequence
%   5) Let the user:
%        - choose the sequence to inspect
%        - choose the active source
%        - scan low / high cutoff frequencies
%        - inspect raw and filtered source-distance maps side by side
%
% Inputs
%   Data/Raw/*.json and Data/Raw/*.bin
%       Raw active acoustic files. JSON and BIN files are paired by stem.
%
% Optional inputs for the "new" geometry-aware loading mode
%   Setup/plattens_local_map.xlsx
%       Local hole coordinates for each platten
%
%   Setup/platten_locations.xlsx
%       Platten mounting information used to reconstruct global geometry
%
% Legacy compatibility
%   If the two Excel files above are absent, the script falls back
%   automatically to the legacy JSON-only loading mode.
%
% Outputs
%   No files are saved.
% -----------------------------------------------------------------------------

%% Initialization

close all
clearvars
clc

filePath = matlab.desktop.editor.getActiveFilename;
scriptFolder = fileparts(filePath);
repoRoot = findParentWithFolders(scriptFolder, "src");
addpath(genpath(fullfile(repoRoot, "src")), '-begin')

%% Directories and data

experimentDirectory = findParentWithFolders(scriptFolder, ["Data","Figures","Setup","Scripts"]);
dataDirectory = fullfile(experimentDirectory, "Data");
rawDataDirectory = fullfile(dataDirectory, "Raw");
setupDirectory = fullfile(experimentDirectory, "Setup");

%% [USER INPUT] - Loading mode

localPositionsPath = fullfile(setupDirectory, "plattens_local_map.xlsx");
plattenLocationsPath = fullfile(setupDirectory, "platten_locations.xlsx");
loadOptions = buildLoadOptions(localPositionsPath, plattenLocationsPath);

%% [USER INPUT] - Filter options

% Low cutoff frequency interval [Hz]
lowFreq = [1.5e5 5e5];

% High cutoff frequency interval [Hz]
highFreq = [8e5 1.2e6];

% Number of tested values in each interval
numFreq = 5;

% Butterworth filter order
order = 4;

% Moving RMS window length [samples]
windowSamples = 80;

%% Load all acoustic sequences

maxNumSequences = 1e6;
[metadata, data] = getAcousticsData( ...
    rawDataDirectory, ...
    maxNumSequences, ...
    loadOptions{:});

numSequences = size(data, 1);
if numSequences == 0
    error('visualizeTrace:NoSequences', 'No acoustic sequences were loaded from %s.', rawDataDirectory)
end

FsAll = arrayfun(@(idx) getSamplingFrequency(metadata, idx), 1:numSequences);
if any(abs(FsAll - FsAll(1)) > eps(FsAll(1)))
    error('visualizeTrace:SamplingFrequencyMismatch', ...
        'Loaded sequences do not all share the same sampling frequency. Split the inspection by acquisition settings.')
end

Fs = FsAll(1);

%% Launch viewer

launchTraceViewer(metadata, data, lowFreq, highFreq, numFreq, Fs, order, windowSamples)

%% Optional example - onset-aligned synthetic Ricker arrival
%
% This block is intentionally disabled for now. It shows how the simplified
% synthetic helper can be called from the same workflow as visualizeTrace.
%
% To try it, change the helper below to return true and adapt the user
% inputs.
runSyntheticExample = shouldRunSyntheticExample();
runSyntheticExample=true;
if runSyntheticExample
    sequenceIndex = 1;
    sourceIdentifier = 1;   % active source row, source label, or data index
    receiverRow = 1;        % row within the sorted active receiver list
    Vp_mps = 5000;
    f0_Hz = 250e3;
    amplitude = 1;

    [syntheticTrace, syntheticInfo] = buildSyntheticTraceExample( ...
        metadata, data, sequenceIndex, sourceIdentifier, receiverRow, Fs, Vp_mps, f0_Hz, amplitude);

    timeUs = (0:numel(syntheticTrace)-1) / Fs * 1e6;
    figure('Name', 'Synthetic Ricker arrival example');
    plot(timeUs, syntheticTrace, 'k', 'LineWidth', 1.2)
    xlabel('Time (\mu s)')
    ylabel('Amplitude')
    title(sprintf(['Synthetic arrival | Seq %d | S%d - R%d | d = %.2f mm | ' ...
        'arrival = %.2f \\mus'], ...
        sequenceIndex, syntheticInfo.sourceLabel, syntheticInfo.receiverLabel, ...
        1e3 * syntheticInfo.distance_m, 1e6 * syntheticInfo.arrivalTime_s))
    grid on
end

%% Local functions

function Fs = getSamplingFrequency(metadata, sequenceIndex)
meta = getSequenceMetadata(metadata, sequenceIndex);
Fs = meta.ActiveAcoustic.SamplingFrequency_MHz_ * 1e6;
end

function tf = shouldRunSyntheticExample()
tf = false;
end

function [syntheticTrace, syntheticInfo] = buildSyntheticTraceExample(metadata, data, sequenceIndex, sourceIdentifier, receiverRow, Fs, Vp_mps, f0_Hz, amplitude)
[~, ~, nSrc, nRcv] = size(data);
[sourceIndices, receiverIndices, sourceLabels, receiverLabels] = ...
    getActiveChannelSelection(metadata, sequenceIndex, nSrc, nRcv);

if isempty(sourceIndices) || isempty(receiverIndices)
    error('visualizeTrace:NoActiveChannelsForSynthetic', ...
        'No active source or receiver channels were found for sequence %d.', sequenceIndex)
end

[sourceRow, sourceDataIndex, sourceLabel] = resolveSourceIdentifier(sourceIdentifier, sourceIndices, sourceLabels);
meta = getSequenceMetadata(metadata, sequenceIndex);
[receiverDataIndicesSorted, receiverLabelsSorted, receiverDistances] = ...
    getSortedReceivers(meta, sourceRow, receiverIndices, receiverLabels);

if receiverRow < 1 || receiverRow > numel(receiverDataIndicesSorted) || floor(receiverRow) ~= receiverRow
    error('visualizeTrace:ReceiverRowOutOfRange', ...
        'receiverRow must be an integer between 1 and %d.', numel(receiverDataIndicesSorted))
end

receiverLabel = receiverLabelsSorted(receiverRow);
distance_m = receiverDistances(receiverRow);
time_s = (0:size(data, 2)-1) / Fs;

[syntheticTrace, syntheticInfo] = syntheticRickerArrival( ...
    time_s, distance_m, Vp_mps, f0_Hz, ...
    "LaunchTime_s", 0, ...
    "Amplitude", amplitude, ...
    "Polarity", "positive", ...
    "OnsetCycles", 1.5, ...
    "ArrivalReference", "onset");

syntheticInfo.sequenceIndex = sequenceIndex;
syntheticInfo.sourceRow = sourceRow;
syntheticInfo.sourceDataIndex = sourceDataIndex;
syntheticInfo.sourceLabel = sourceLabel;
syntheticInfo.receiverRow = receiverRow;
syntheticInfo.receiverLabel = receiverLabel;
end

function meta = getSequenceMetadata(metadata, sequenceIndex)
if isstruct(metadata) && isscalar(metadata)
    meta = metadata;
    return;
end

for imeta = 1:numel(metadata)
    seqRange = metadata(imeta).sequences;
    if sequenceIndex >= seqRange(1) && sequenceIndex <= seqRange(2)
        meta = metadata(imeta);
        return;
    end
end

error('visualizeTrace:MissingSequenceMetadata', ...
    'Could not match sequence %d to its acquisition metadata.', sequenceIndex)
end

function [sourceIndices, receiverIndices, sourceLabels, receiverLabels] = getActiveChannelSelection(metadata, sequenceIndex, nSrc, nRcv)
meta = getSequenceMetadata(metadata, sequenceIndex);
transducers = meta.myTransducers;

sourceChannels = double(transducers.channel(transducers.type == 'S'));
receiverChannels = double(transducers.channel(transducers.type == 'R'));

[sourceIndices, sourceLabels] = mapChannelsToDataIndices(sourceChannels, nSrc, 'visualizeTrace:SourceChannelOutOfRange');
[receiverIndices, receiverLabels] = mapChannelsToDataIndices(receiverChannels, nRcv, 'visualizeTrace:ReceiverChannelOutOfRange');
end

function [indices, labels] = mapChannelsToDataIndices(channels, dimSize, errorId)
channels = unique(double(channels(:)), 'stable');

if isempty(channels)
    indices = [];
    labels = [];
    return;
end

if all(channels >= 0) && all(channels < dimSize)
    indices = channels + 1;
    labels = channels;
elseif all(channels >= 1) && all(channels <= dimSize)
    indices = channels;
    labels = channels;
else
    error(errorId, 'Active channel list is incompatible with data dimensions.')
end

indices = reshape(indices, 1, []);
labels = reshape(labels, 1, []);
end

function [sourceRow, sourceDataIndex, sourceLabel] = resolveSourceIdentifier(sourceIdentifier, sourceIndices, sourceLabels)
sourceRow = find(sourceLabels == sourceIdentifier, 1, 'first');

if isempty(sourceRow)
    sourceRow = find(sourceIndices == sourceIdentifier, 1, 'first');
end

if isempty(sourceRow)
    if sourceIdentifier >= 1 && sourceIdentifier <= numel(sourceIndices) && floor(sourceIdentifier) == sourceIdentifier
        sourceRow = sourceIdentifier;
    end
end

if isempty(sourceRow)
    error('visualizeTrace:UnknownSource', ...
        ['Source %d was not found in the active source list.\n' ...
         'Active source labels: %s\n' ...
         'Active source data indices: %s\n' ...
         'You can pass either a source label, a data index, or the position within the active source list.'], ...
        sourceIdentifier, mat2str(sourceLabels), mat2str(sourceIndices))
end

sourceDataIndex = sourceIndices(sourceRow);
sourceLabel = sourceLabels(sourceRow);
end

function launchTraceViewer(metadata, data, lowFreq, highFreq, numFreq, Fs, order, windowSamplesDefault)
lowVals = linspace(lowFreq(1), lowFreq(2), numFreq);
highVals = linspace(highFreq(1), highFreq(2), numFreq);

[nSeq, nTime, nSrc, nRcv] = size(data);
timeUsAll = (0:nTime-1) / Fs * 1e6;

selectedSeq = 1;
selectedSourceRow = 1;
cachedFilteredSeq = [];
cachedFiltGrid = [];

[activeSourceIndices, activeReceiverIndices, sourceLabels, receiverLabels] = ...
    getActiveChannelSelection(metadata, selectedSeq, nSrc, nRcv);

f = uifigure('Name', 'Trace Distance Viewer', 'Position', [100 100 1460 760]);

sequenceItems = compose('Sequence %d', 1:nSeq);
uilabel(f, 'Position', [20 710 90 22], 'Text', 'Sequence');
uidropdown(f, ...
    'Items', sequenceItems, ...
    'ItemsData', 1:nSeq, ...
    'Value', selectedSeq, ...
    'Position', [20 685 130 22], ...
    'ValueChangedFcn', @(src, ~) updateSequence(src.Value));

uilabel(f, 'Position', [20 640 90 22], 'Text', 'Source');
lblSource = uilabel(f, 'Position', [20 615 130 22], 'Text', '');
ddSource = uidropdown(f, ...
    'Items', {'Source 1'}, ...
    'ItemsData', 1, ...
    'Value', 1, ...
    'Position', [20 585 130 22]);

uilabel(f, 'Position', [20 555 100 22], 'Text', 'Low freq (Hz)');
sldLow = uislider(f, 'Position', [20 545 200 3], 'Limits', [1 numFreq], 'Value', 1);
sldLow.MajorTicks = 1:numFreq;
sldLow.MajorTickLabels = compose('%.0f', lowVals);

uilabel(f, 'Position', [20 500 100 22], 'Text', 'High freq (Hz)');
sldHigh = uislider(f, 'Position', [20 490 200 3], 'Limits', [1 numFreq], 'Value', numFreq);
sldHigh.MajorTicks = 1:numFreq;
sldHigh.MajorTickLabels = compose('%.0f', highVals);

uilabel(f, 'Position', [20 445 80 22], 'Text', 'Start idx');
edtStart = uieditfield(f, 'numeric', 'Position', [100 445 80 22], 'Value', 1);

uilabel(f, 'Position', [20 405 80 22], 'Text', 'End idx');
edtEnd = uieditfield(f, 'numeric', 'Position', [100 405 80 22], 'Value', nTime);

uilabel(f, 'Position', [20 365 80 22], 'Text', 'Normalize');
ddNormalize = uidropdown(f, ...
    'Items', {'each', 'global', 'none'}, ...
    'Value', 'each', ...
    'Position', [100 365 100 22]);

uilabel(f, 'Position', [20 325 80 22], 'Text', 'Amp scale');
edtScale = uieditfield(f, 'numeric', 'Position', [100 325 80 22], 'Value', 0.35, 'Limits', [eps Inf]);

uilabel(f, 'Position', [20 285 95 22], 'Text', 'RMS window');
edtWindow = uieditfield(f, 'numeric', ...
    'Position', [100 285 80 22], ...
    'Value', windowSamplesDefault, ...
    'RoundFractionalValues', true, ...
    'Limits', [1 Inf]);

axRaw = uiaxes(f, 'Position', [260 60 560 640]);
title(axRaw, 'Filtered trace map')
xlabel(axRaw, 'Time (\mu s)')
ylabel(axRaw, 'Receiver sorted by distance')

axFilt = uiaxes(f, 'Position', [860 60 560 640]);
title(axFilt, 'Moving RMS intensity map')
xlabel(axFilt, 'Time (\mu s)')
ylabel(axFilt, 'Receiver sorted by distance')

ddSource.ValueChangedFcn = @(src, ~) updateSource(src.Value);
sldLow.ValueChangedFcn = @(~, ~) updatePlot();
sldHigh.ValueChangedFcn = @(~, ~) updatePlot();
edtStart.ValueChangedFcn = @(~, ~) updatePlot();
edtEnd.ValueChangedFcn = @(~, ~) updatePlot();
ddNormalize.ValueChangedFcn = @(~, ~) updatePlot();
edtScale.ValueChangedFcn = @(~, ~) updatePlot();
edtWindow.ValueChangedFcn = @(~, ~) updatePlot();

refreshSourceSlider();
updatePlot();

    function updateSequence(value)
        previousSourceLabel = [];
        if ~isempty(sourceLabels) && selectedSourceRow <= numel(sourceLabels)
            previousSourceLabel = sourceLabels(selectedSourceRow);
        end

        selectedSeq = value;
        [activeSourceIndices, activeReceiverIndices, sourceLabels, receiverLabels] = ...
            getActiveChannelSelection(metadata, selectedSeq, nSrc, nRcv);

        selectedSourceRow = findMatchingRow(sourceLabels, previousSourceLabel);
        refreshSourceSlider();
        updatePlot();
    end

    function refreshSourceSlider()
        if isempty(sourceLabels)
            ddSource.Items = {'No active source'};
            ddSource.ItemsData = 1;
            ddSource.Value = 1;
            lblSource.Text = 'No active source';
            return;
        end

        selectedSourceRow = min(max(1, selectedSourceRow), numel(sourceLabels));
        ddSource.Items = cellstr(compose('S%d', sourceLabels));
        ddSource.ItemsData = num2cell(1:numel(sourceLabels));
        ddSource.Value = selectedSourceRow;
        lblSource.Text = sprintf('Selected: S%d', sourceLabels(selectedSourceRow));
    end

    function updateSource(value)
        selectedSourceRow = value;
        updatePlot();
    end

    function updatePlot()
        if isempty(activeSourceIndices) || isempty(activeReceiverIndices)
            cla(axRaw);
            cla(axFilt);
            title(axRaw, 'No active source/receiver channels found in metadata');
            title(axFilt, 'No active source/receiver channels found in metadata');
            lblSource.Text = 'No active source';
            return;
        end

        selectedSourceRow = min(max(1, round(ddSource.Value)), numel(activeSourceIndices));
        ddSource.Value = selectedSourceRow;
        lblSource.Text = sprintf('Selected: S%d', sourceLabels(selectedSourceRow));

        lowIdx = round(sldLow.Value);
        highIdx = round(sldHigh.Value);
        t1 = max(1, round(edtStart.Value));
        t2 = min(nTime, round(edtEnd.Value));
        amplitudeScale = edtScale.Value;
        windowSamples = round(edtWindow.Value);
        normalizeMode = lower(string(ddNormalize.Value));

        if t1 >= t2
            cla(axRaw);
            cla(axFilt);
            title(axRaw, 'Invalid time window');
            title(axFilt, 'Invalid time window');
            return;
        end

        if lowVals(lowIdx) >= highVals(highIdx)
            cla(axRaw);
            cla(axFilt);
            title(axRaw, 'Invalid frequency range');
            title(axFilt, 'Invalid frequency range');
            return;
        end

        if ~(isfinite(amplitudeScale) && amplitudeScale > 0)
            cla(axRaw);
            cla(axFilt);
            title(axRaw, 'Amplitude scale must be positive');
            title(axFilt, 'Amplitude scale must be positive');
            return;
        end

        if ~(isfinite(windowSamples) && windowSamples >= 1)
            cla(axRaw);
            cla(axFilt);
            title(axRaw, 'RMS window must be a positive integer');
            title(axFilt, 'RMS window must be a positive integer');
            return;
        end

        meta = getSequenceMetadata(metadata, selectedSeq);
        [receiverDataIndicesSorted, receiverLabelsSorted, receiverDistances] = ...
            getSortedReceivers(meta, selectedSourceRow, activeReceiverIndices, receiverLabels);

        sourceDataIndex = activeSourceIndices(selectedSourceRow);
        sourceLabel = sourceLabels(selectedSourceRow);
        timeMask = false(size(timeUsAll));
        timeMask(t1:t2) = true;

        dataFiltGrid = getFilteredGridForSequence(selectedSeq);
        filtTraces = squeeze(dataFiltGrid{lowIdx, highIdx}(1, :, sourceDataIndex, receiverDataIndicesSorted))';
        filtTraces = ensureTraceMatrix(filtTraces, numel(receiverDataIndicesSorted));
        plotDistanceMap(axRaw, filtTraces, timeUsAll, timeMask, receiverLabelsSorted, receiverDistances, ...
            normalizeMode, amplitudeScale, ...
            sprintf('Filtered | Seq %d | Source S%d | %.0f - %.0f Hz', ...
                selectedSeq, sourceLabel, lowVals(lowIdx), highVals(highIdx)));

        energyTraces = movingRmsTraces(filtTraces, windowSamples);
        plotDistanceMap(axFilt, energyTraces, timeUsAll, timeMask, receiverLabelsSorted, receiverDistances, ...
            normalizeMode, amplitudeScale, ...
            sprintf('Moving RMS | Seq %d | Source S%d | Window %d samples', ...
                selectedSeq, sourceLabel, windowSamples));
    end

    function dataFiltGrid = getFilteredGridForSequence(sequenceIndex)
        if isequal(cachedFilteredSeq, sequenceIndex) && ~isempty(cachedFiltGrid)
            dataFiltGrid = cachedFiltGrid;
            return;
        end

        cachedFiltGrid = gridFilter(data(sequenceIndex, :, :, :), lowFreq, highFreq, numFreq, Fs, order);
        cachedFilteredSeq = sequenceIndex;
        dataFiltGrid = cachedFiltGrid;
    end
end

function energyTraces = movingRmsTraces(traces, windowSamples)
energyTraces = sqrt(movmean(traces.^2, windowSamples, 2));
end

function plotDistanceMap(ax, traces, timeUs, timeMask, receiverLabels, receiverDistances, normalizeMode, amplitudeScale, plotTitle)
timeUs = timeUs(timeMask);
traces = traces(:, timeMask);
tracesScaled = scaleTraces(traces, normalizeMode, amplitudeScale);

cla(ax);
hold(ax, 'on')

yBase = 1:size(tracesScaled, 1);
for iTrace = 1:size(tracesScaled, 1)
    plot(ax, timeUs, yBase(iTrace) + tracesScaled(iTrace, :), 'k', 'LineWidth', 0.8)
end

hold(ax, 'off')
set(ax, 'YDir', 'normal')
set(ax, 'YTick', yBase)
set(ax, 'YTickLabel', compose('R%d | %.4g mm', receiverLabels(:), 1e3 * receiverDistances(:)))
xlabel(ax, 'Time (\mu s)')
ylabel(ax, 'Receiver sorted by distance')
title(ax, plotTitle)
grid(ax, 'on')
axis(ax, 'tight')
end

function traces = ensureTraceMatrix(traces, numReceivers)
if size(traces, 1) ~= numReceivers
    traces = reshape(traces, numReceivers, []);
end
end

function tracesScaled = scaleTraces(traces, normalizeMode, amplitudeScale)
switch normalizeMode
    case "each"
        denom = max(abs(traces), [], 2);
        denom(denom == 0) = 1;
        tracesScaled = traces ./ denom;
    case "global"
        denom = max(abs(traces(:)));
        if denom == 0
            denom = 1;
        end
        tracesScaled = traces ./ denom;
    case "none"
        tracesScaled = traces;
    otherwise
        error('visualizeTrace:UnknownNormalizeMode', ...
            'Unknown normalization mode "%s".', normalizeMode)
end

tracesScaled = amplitudeScale * tracesScaled;
end

function [receiverIndicesSorted, receiverLabelsSorted, receiverDistancesSorted] = getSortedReceivers(meta, sourceRow, receiverDataIndices, receiverLabels)
receiverRows = 1:numel(receiverDataIndices);
receiverDistances = computeReceiverDistances(meta.myTransducers, meta.myPlattens, sourceRow, receiverRows);
[receiverDistancesSorted, sortOrder] = sort(receiverDistances, 'ascend');
receiverIndicesSorted = receiverDataIndices(sortOrder);
receiverLabelsSorted = receiverLabels(sortOrder);
end

function receiverDistances = computeReceiverDistances(transducers, plattens, sourceRow, receiverRows)
xyzTransd = calc_global_coord(transducers, plattens);

sourceObjectIndex = sourceRow;
receiverObjectIndices = transducers.n_sources + receiverRows(:);

if sourceObjectIndex < 1 || sourceObjectIndex > size(xyzTransd, 1)
    error('visualizeTrace:SourceGeometryIndexOutOfRange', ...
        'Computed source geometry index %d is out of range.', sourceObjectIndex)
end

if any(receiverObjectIndices < 1) || any(receiverObjectIndices > size(xyzTransd, 1))
    error('visualizeTrace:ReceiverGeometryIndexOutOfRange', ...
        ['Computed receiver geometry indices are out of range.\n' ...
         'Receiver rows in active list: %s\n' ...
         'Computed receiver geometry indices: %s'], ...
        mat2str(receiverRows(:)'), mat2str(receiverObjectIndices(:)'))
end

sourceXYZ = xyzTransd(sourceObjectIndex, :);
receiverXYZ = xyzTransd(receiverObjectIndices, :);
deltaXYZ = receiverXYZ - sourceXYZ;
receiverDistances = sqrt(sum(deltaXYZ.^2, 2));
end

function rowIndex = findMatchingRow(labels, targetLabel)
if isempty(labels) || isempty(targetLabel)
    rowIndex = 1;
    return;
end

matchIndex = find(labels == targetLabel, 1, 'first');
if isempty(matchIndex)
    rowIndex = 1;
else
    rowIndex = matchIndex;
end
end

function loadOptions = buildLoadOptions(localPositionsPath, plattenLocationsPath)
hasLocalPositions = isfile(localPositionsPath);
hasPlattenLocations = isfile(plattenLocationsPath);

if hasLocalPositions && hasPlattenLocations
    loadOptions = { ...
        "localPositionsFile", localPositionsPath, ...
        "plattenLocationsFile", plattenLocationsPath};
elseif ~hasLocalPositions && ~hasPlattenLocations
    loadOptions = {};
else
    error('visualizeTrace:IncompleteSetupFiles', ...
        ['Found only one setup Excel file. Provide both "%s" and "%s", ', ...
         'or remove both to use legacy JSON-only loading.'], ...
        localPositionsPath, plattenLocationsPath)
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
        return;
    end

    nextDir = string(fileparts(currentDir));
    if nextDir == currentDir
        error("Could not find a parent directory containing: %s", strjoin(requiredFolderNames, ", "));
    end

    currentDir = nextDir;
end
end
