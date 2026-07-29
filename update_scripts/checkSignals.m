%% checkSignals.m
% -----------------------------------------------------------------------------
% Standalone acoustic signal checker (GEL - EPFL - 2026)
%
% This single file:
%   1) reads paired JSON/BIN active-acoustic files,
%   2) loads every source-receiver pair stored in the BIN files,
%   3) applies a zero-phase Butterworth bandpass filter, and
%   4) opens an interactive sequence/source/receiver viewer.
%
% No labAcoustics repository, sensor geometry, Excel setup file, or external
% helper function is required. Only MATLAB built-ins are used.
%
% Folder discovery:
%   - Set rawDataDirectory below to the folder containing the JSON/BIN files; or
%   - leave it empty. The script searches its folder and parent folders for
%     Data/Raw, then opens a folder chooser if no Data/Raw folder is found.
%
% Channel labels are zero-based (S0, S1, ... and R0, R1, ...), while the status
% box also reports the corresponding one-based MATLAB array indices.
% -----------------------------------------------------------------------------

%% Initialization

close all
clearvars
clc

%% [USER INPUT] - Data and filter settings

% Optional explicit path to the folder containing paired .json and .bin files.
% Example: rawDataDirectory = "/path/to/experiment/Data/Raw";
rawDataDirectory = "";

% Maximum total number of sequences to load across all BIN files.
maxNumSequences = 1e6;

% Intervals used to populate the low- and high-cutoff menus [Hz].
lowFreq = [1e4 5e5];
highFreq = [8e5 1.2e6];

% Number of values in each cutoff interval.
numFreq = 5;

% Initial Butterworth order and moving-RMS window [samples].
filterOrder = 4;
windowSamples = 80;

%% Locate and load the acoustic files

scriptPath = mfilename('fullpath');
if strlength(rawDataDirectory) == 0
    rawDataDirectory = locateRawDataDirectory(fileparts(scriptPath));
end

[data, samplingFrequencies, sequenceOrigins] = loadAcousticFiles( ...
    rawDataDirectory, maxNumSequences);

launchSignalViewer( ...
    data, samplingFrequencies, sequenceOrigins, ...
    lowFreq, highFreq, numFreq, filterOrder, windowSamples)

%% Local functions

function rawDataDirectory = locateRawDataDirectory(startDirectory)
% Search upward for Data/Raw. If it is not nearby, ask the user.

if strlength(string(startDirectory)) == 0
    startDirectory = pwd;
end

currentDirectory = string(startDirectory);
while true
    candidate = fullfile(currentDirectory, "Data", "Raw");
    if isfolder(candidate)
        rawDataDirectory = candidate;
        return
    end

    parentDirectory = string(fileparts(currentDirectory));
    if parentDirectory == currentDirectory
        break
    end
    currentDirectory = parentDirectory;
end

selectedDirectory = uigetdir(char(startDirectory), ...
    'Select the folder containing paired acoustic JSON/BIN files');
if isequal(selectedDirectory, 0)
    error('checkSignals:NoDataDirectory', ...
        'No acoustic data directory was selected.')
end
rawDataDirectory = string(selectedDirectory);
end

function [data, samplingFrequencies, sequenceOrigins] = loadAcousticFiles(rawDataDirectory, maxNumSequences)
% Read all compatible JSON/BIN pairs without loading geometry information.

rawDataDirectory = string(rawDataDirectory);
if ~isfolder(rawDataDirectory)
    error('checkSignals:DataDirectoryNotFound', ...
        'The acoustic data directory does not exist: %s', rawDataDirectory)
end

if ~(isscalar(maxNumSequences) && isfinite(maxNumSequences) && ...
        maxNumSequences >= 1 && floor(maxNumSequences) == maxNumSequences)
    error('checkSignals:InvalidSequenceLimit', ...
        'maxNumSequences must be a positive integer.')
end

jsonFiles = dir(fullfile(rawDataDirectory, '*.json'));
if isempty(jsonFiles)
    error('checkSignals:NoJsonFiles', ...
        'No JSON files were found in %s.', rawDataDirectory)
end

[~, sortOrder] = sort(lower(string({jsonFiles.name})));
jsonFiles = jsonFiles(sortOrder);

dataBlocks = cell(0, 1);
frequencyBlocks = cell(0, 1);
originBlocks = cell(0, 1);
numLoaded = 0;
referenceSize = [];

fprintf('Acoustic JSON files found in %s:\n', rawDataDirectory)
for iFile = 1:numel(jsonFiles)
    jsonName = string(jsonFiles(iFile).name);
    jsonPath = fullfile(rawDataDirectory, jsonName);
    [~, fileStem] = fileparts(jsonPath);
    binPath = fullfile(rawDataDirectory, string(fileStem) + ".bin");

    if ~isfile(binPath)
        warning('checkSignals:MissingBinFile', ...
            'Skipping %s because its matching BIN file was not found.', jsonName)
        continue
    end

    fprintf('  Loading %s\n', jsonName)
    jsonHeader = jsondecode(fileread(jsonPath));
    acquisition = getAcquisitionParameters(jsonHeader, jsonName);

    remainingSequences = maxNumSequences - numLoaded;
    [fileData, numAvailable, dataType] = readAcousticBinary( ...
        binPath, jsonHeader, acquisition, remainingSequences);

    if isempty(fileData)
        warning('checkSignals:NoCompleteSequences', ...
            'Skipping %s because it contains no complete sequence.', binPath)
        continue
    end

    currentSize = [size(fileData, 2), size(fileData, 3), size(fileData, 4)];
    if isempty(referenceSize)
        referenceSize = currentSize;
    elseif ~isequal(currentSize, referenceSize)
        error('checkSignals:IncompatibleFileDimensions', ...
            ['All loaded files must have the same points/source/receiver dimensions.\n' ...
             '%s contains [%d %d %d]; expected [%d %d %d].'], ...
            jsonName, currentSize(1), currentSize(2), currentSize(3), ...
            referenceSize(1), referenceSize(2), referenceSize(3))
    end

    numFromFile = size(fileData, 1);
    dataBlocks{end + 1, 1} = fileData; %#ok<AGROW>
    frequencyBlocks{end + 1, 1} = repmat(acquisition.Fs, numFromFile, 1); %#ok<AGROW>
    originBlocks{end + 1, 1} = compose('%s #%d', string(fileStem), 1:numFromFile)'; %#ok<AGROW>
    numLoaded = numLoaded + numFromFile;

    fprintf('    %d of %d sequence(s), %s data\n', ...
        numFromFile, numAvailable, dataType)

    if numLoaded >= maxNumSequences
        if iFile < numel(jsonFiles) || numFromFile < numAvailable
            warning('checkSignals:SequenceLimitReached', ...
                'Stopped after loading maxNumSequences = %d.', maxNumSequences)
        end
        break
    end
end

if isempty(dataBlocks)
    error('checkSignals:NoSequences', ...
        'No complete acoustic sequences could be loaded from %s.', rawDataDirectory)
end

data = vertcat(dataBlocks{:});
samplingFrequencies = vertcat(frequencyBlocks{:});
sequenceOrigins = string(vertcat(originBlocks{:}));
fprintf('Total sequences loaded: %d\n', size(data, 1))
end

function acquisition = getAcquisitionParameters(jsonHeader, jsonName)
% Only four acquisition fields are needed; all geometry is intentionally ignored.

if ~isfield(jsonHeader, 'ActiveAcousticInfos') || ...
        ~isstruct(jsonHeader.ActiveAcousticInfos)
    error('checkSignals:MissingAcousticInfo', ...
        '%s has no ActiveAcousticInfos structure.', jsonName)
end

activeInfo = jsonHeader.ActiveAcousticInfos;
acquisition.nPoints = getRequiredScalar(activeInfo, ...
    {'NumberOfPoints'}, jsonName);
acquisition.nSources = getRequiredScalar(activeInfo, ...
    {'NumberOfSources'}, jsonName);
acquisition.nReceivers = getRequiredScalar(activeInfo, ...
    {'NumberOfReceivers'}, jsonName);
samplingMHz = getRequiredScalar(activeInfo, ...
    {'SamplingFrequency_MHz_', 'SamplingFrequency_MHz'}, jsonName);
acquisition.Fs = samplingMHz * 1e6;

integerValues = [acquisition.nPoints, acquisition.nSources, acquisition.nReceivers];
if any(integerValues < 1) || any(floor(integerValues) ~= integerValues)
    error('checkSignals:InvalidAcquisitionDimensions', ...
        '%s contains invalid points/source/receiver dimensions.', jsonName)
end

if ~(isfinite(acquisition.Fs) && acquisition.Fs > 0)
    error('checkSignals:InvalidSamplingFrequency', ...
        '%s contains an invalid sampling frequency.', jsonName)
end
end

function value = getRequiredScalar(structure, candidateNames, jsonName)
% Match exact or MATLAB-normalized field names to tolerate minor JSON variants.

fieldNames = fieldnames(structure);
normalizedFields = matlab.lang.makeValidName(fieldNames);
match = [];

for iCandidate = 1:numel(candidateNames)
    candidate = matlab.lang.makeValidName(candidateNames{iCandidate});
    match = find(strcmpi(normalizedFields, candidate), 1, 'first');
    if ~isempty(match)
        break
    end
end

if isempty(match)
    error('checkSignals:MissingJsonField', ...
        '%s is missing the required field %s.', ...
        jsonName, strjoin(string(candidateNames), ' or '))
end

value = structure.(fieldNames{match});
if ischar(value) || isstring(value)
    value = str2double(string(value));
end

if ~(isnumeric(value) && isscalar(value) && isfinite(value))
    error('checkSignals:InvalidJsonField', ...
        'Field %s in %s must contain one finite numeric value.', ...
        fieldNames{match}, jsonName)
end
value = double(value);
end

function [fileData, numAvailable, dataType] = readAcousticBinary(binPath, jsonHeader, acquisition, maxToLoad)
% Read the native acquisition layout and return [sequence,time,source,receiver].

fileInfo = dir(binPath);
fid = fopen(binPath, 'r');
if fid < 0
    error('checkSignals:CannotOpenBin', 'Could not open %s.', binPath)
end
fileCleanup = onCleanup(@() fclose(fid));

headerWords = fread(fid, 1, 'double');
if isempty(headerWords) || ~isfinite(headerWords)
    error('checkSignals:InvalidBinHeader', ...
        '%s does not start with a valid binary-header size.', binPath)
end
headerBytes = (headerWords + 1) * 8;
if headerBytes < 8 || floor(headerBytes) ~= headerBytes || headerBytes > fileInfo.bytes
    error('checkSignals:InvalidBinHeader', ...
        '%s contains an invalid binary-header size.', binPath)
end

bytesPerValue = inferBytesPerValue(jsonHeader, fileInfo.bytes - headerBytes, acquisition);
valuesPerSequence = acquisition.nPoints * acquisition.nSources * acquisition.nReceivers;
bytesPerSequence = valuesPerSequence * bytesPerValue;
payloadBytes = fileInfo.bytes - headerBytes;
numAvailable = floor(payloadBytes / bytesPerSequence);

trailingBytes = mod(payloadBytes, bytesPerSequence);
if trailingBytes ~= 0
    warning('checkSignals:IncompleteSequence', ...
        ['%s ends with %d byte(s) that do not form a complete sequence; ' ...
         'the incomplete tail will be ignored.'], binPath, trailingBytes)
end

numToLoad = min(numAvailable, maxToLoad);
if numToLoad == 0
    fileData = [];
    dataType = "unknown";
    return
end

if bytesPerValue == 2
    precision = 'int16=>double';
    amplitudeScale = 2^-3 / (2^12 - 1);
    dataType = "int16";
else
    precision = 'double=>double';
    amplitudeScale = 1;
    dataType = "double";
end

seekStatus = fseek(fid, headerBytes, 'bof');
if seekStatus ~= 0
    error('checkSignals:BinSeekFailed', ...
        'Could not seek to the data payload in %s.', binPath)
end

[rawValues, count] = fread(fid, [valuesPerSequence, numToLoad], precision);
expectedCount = valuesPerSequence * numToLoad;
if count ~= expectedCount
    error('checkSignals:UnexpectedEndOfBin', ...
        'Expected %d values but read %d from %s.', expectedCount, count, binPath)
end
rawValues = rawValues * amplitudeScale;

% On disk each sequence is [time, receiver, source].
rawValues = reshape(rawValues, [ ...
    acquisition.nPoints, acquisition.nReceivers, ...
    acquisition.nSources, numToLoad]);
fileData = permute(rawValues, [4 1 3 2]);
end

function bytesPerValue = inferBytesPerValue(jsonHeader, payloadBytes, acquisition)
% Acquisitions from October 2019 onward use int16; older files use double.
% If the recording date is unavailable, infer the type from payload divisibility.

recordingYear = nan;
recordingMonth = nan;
if isfield(jsonHeader, 'TestInfos') && isstruct(jsonHeader.TestInfos) && ...
        isfield(jsonHeader.TestInfos, 'Date_Time')
    dateText = char(string(jsonHeader.TestInfos.Date_Time));
    dateParts = regexp(dateText, '^(\d{4})-(\d{2})', 'tokens', 'once');
    if ~isempty(dateParts)
        recordingYear = str2double(dateParts{1});
        recordingMonth = str2double(dateParts{2});
    end
end

valuesPerSequence = acquisition.nPoints * acquisition.nSources * acquisition.nReceivers;
isInt16Compatible = payloadBytes >= 2 * valuesPerSequence && ...
    mod(payloadBytes, 2 * valuesPerSequence) == 0;
isDoubleCompatible = payloadBytes >= 8 * valuesPerSequence && ...
    mod(payloadBytes, 8 * valuesPerSequence) == 0;

if isfinite(recordingYear) && isfinite(recordingMonth)
    if recordingYear > 2019 || (recordingYear == 2019 && recordingMonth >= 10)
        bytesPerValue = 2;
    else
        bytesPerValue = 8;
    end
    return
end

if isInt16Compatible && ~isDoubleCompatible
    bytesPerValue = 2;
elseif isDoubleCompatible && ~isInt16Compatible
    bytesPerValue = 8;
elseif isInt16Compatible && isDoubleCompatible
    error('checkSignals:AmbiguousBinType', ...
        ['The BIN payload is compatible with both int16 and double data, and ' ...
         'TestInfos.Date_Time is unavailable. Add the acquisition date to the JSON.'])
else
    error('checkSignals:UnknownBinType', ...
        ['The BIN payload size is incompatible with both supported formats ' ...
         '(int16 and double).'])
end
end

function launchSignalViewer(data, samplingFrequencies, sequenceOrigins, lowFreq, highFreq, numFreq, filterOrderDefault, windowSamplesDefault)
lowVals = linspace(lowFreq(1), lowFreq(2), numFreq);
highVals = linspace(highFreq(1), highFreq(2), numFreq);

[nSeq, nTime, nSrc, nRcv] = size(data);
sourceLabels = 0:(nSrc - 1);
receiverLabels = 0:(nRcv - 1);

selectedSeq = 1;
selectedSrc = 1;
selectedRcv = 1;
cachedKey = [];
cachedFilteredTrace = [];

f = uifigure('Name', 'Acoustic Signal Checker - All S-R Pairs', ...
    'Position', [100 100 1280 720]);

uilabel(f, 'Position', [20 670 90 22], 'Text', 'Sequence');
ddSequence = uidropdown(f, ...
    'Items', cellstr(compose('Sequence %d', 1:nSeq)), ...
    'ItemsData', num2cell(1:nSeq), ...
    'Value', selectedSeq, ...
    'Position', [20 645 150 22]);

uilabel(f, 'Position', [20 605 90 22], 'Text', 'Source');
ddSource = uidropdown(f, ...
    'Items', cellstr(compose('S%d', sourceLabels)), ...
    'ItemsData', num2cell(1:nSrc), ...
    'Value', selectedSrc, ...
    'Position', [20 580 150 22]);

uilabel(f, 'Position', [20 540 90 22], 'Text', 'Receiver');
ddReceiver = uidropdown(f, ...
    'Items', cellstr(compose('R%d', receiverLabels)), ...
    'ItemsData', num2cell(1:nRcv), ...
    'Value', selectedRcv, ...
    'Position', [20 515 150 22]);

uilabel(f, 'Position', [20 475 110 22], 'Text', 'Low cutoff (Hz)');
ddLow = uidropdown(f, ...
    'Items', cellstr(compose('%.0f', lowVals)), ...
    'ItemsData', num2cell(1:numFreq), ...
    'Value', 1, ...
    'Position', [20 450 150 22]);

uilabel(f, 'Position', [20 410 110 22], 'Text', 'High cutoff (Hz)');
ddHigh = uidropdown(f, ...
    'Items', cellstr(compose('%.0f', highVals)), ...
    'ItemsData', num2cell(1:numFreq), ...
    'Value', numFreq, ...
    'Position', [20 385 150 22]);

uilabel(f, 'Position', [20 345 80 22], 'Text', 'Filter order');
edtOrder = uieditfield(f, 'numeric', ...
    'Position', [100 345 70 22], ...
    'Value', filterOrderDefault, ...
    'RoundFractionalValues', true, ...
    'Limits', [1 Inf]);

uilabel(f, 'Position', [20 305 80 22], 'Text', 'Start idx');
edtStart = uieditfield(f, 'numeric', ...
    'Position', [100 305 70 22], ...
    'Value', 1, ...
    'RoundFractionalValues', true, ...
    'Limits', [1 nTime]);

uilabel(f, 'Position', [20 265 80 22], 'Text', 'End idx');
edtEnd = uieditfield(f, 'numeric', ...
    'Position', [100 265 70 22], ...
    'Value', nTime, ...
    'RoundFractionalValues', true, ...
    'Limits', [1 nTime]);

uilabel(f, 'Position', [20 225 80 22], 'Text', 'RMS window');
edtWindow = uieditfield(f, 'numeric', ...
    'Position', [100 225 70 22], ...
    'Value', windowSamplesDefault, ...
    'RoundFractionalValues', true, ...
    'Limits', [1 Inf]);

chkRemoveMean = uicheckbox(f, ...
    'Text', 'Remove trace mean', ...
    'Position', [20 180 150 22], ...
    'Value', false);

uilabel(f, ...
    'Position', [20 125 180 40], ...
    'Text', sprintf('%d sources x %d receivers\n%d available pairs', ...
        nSrc, nRcv, nSrc * nRcv));

lblStatus = uilabel(f, ...
    'Position', [20 35 195 75], ...
    'Text', '', ...
    'FontColor', [0.65 0 0], ...
    'WordWrap', 'on');

axTrace = uiaxes(f, 'Position', [230 385 1010 300]);
title(axTrace, 'Raw and filtered trace')
xlabel(axTrace, 'Time (microseconds)')
ylabel(axTrace, 'Amplitude')
grid(axTrace, 'on')

axRms = uiaxes(f, 'Position', [230 45 1010 280]);
title(axRms, 'Moving RMS of filtered trace')
xlabel(axRms, 'Time (microseconds)')
ylabel(axRms, 'RMS amplitude')
grid(axRms, 'on')

ddSequence.ValueChangedFcn = @(~, ~) updatePlot();
ddSource.ValueChangedFcn = @(~, ~) updatePlot();
ddReceiver.ValueChangedFcn = @(~, ~) updatePlot();
ddLow.ValueChangedFcn = @(~, ~) updatePlot();
ddHigh.ValueChangedFcn = @(~, ~) updatePlot();
edtOrder.ValueChangedFcn = @(~, ~) updatePlot();
edtStart.ValueChangedFcn = @(~, ~) updatePlot();
edtEnd.ValueChangedFcn = @(~, ~) updatePlot();
edtWindow.ValueChangedFcn = @(~, ~) updatePlot();
chkRemoveMean.ValueChangedFcn = @(~, ~) updatePlot();

updatePlot();

    function updatePlot()
        selectedSeq = round(ddSequence.Value);
        selectedSrc = round(ddSource.Value);
        selectedRcv = round(ddReceiver.Value);
        lowIdx = round(ddLow.Value);
        highIdx = round(ddHigh.Value);
        order = round(edtOrder.Value);
        t1 = max(1, round(edtStart.Value));
        t2 = min(nTime, round(edtEnd.Value));
        rmsWindow = round(edtWindow.Value);
        removeMean = logical(chkRemoveMean.Value);

        Fs = samplingFrequencies(selectedSeq);
        lowHz = lowVals(lowIdx);
        highHz = highVals(highIdx);

        if t1 >= t2
            showInvalidSelection('End idx must be greater than start idx.');
            return
        end
        if lowHz >= highHz
            showInvalidSelection('Low cutoff must be below high cutoff.');
            return
        end
        if highHz >= Fs / 2
            showInvalidSelection(sprintf( ...
                'High cutoff must be below Nyquist (%.0f Hz).', Fs / 2));
            return
        end

        rawTrace = squeeze(data(selectedSeq, :, selectedSrc, selectedRcv));
        rawTrace = rawTrace(:);
        if removeMean
            rawTrace = rawTrace - mean(rawTrace, 'omitnan');
        end

        cacheKey = [selectedSeq selectedSrc selectedRcv lowIdx highIdx order removeMean];
        if ~isequal(cacheKey, cachedKey)
            cachedFilteredTrace = applyBandpassFilter(rawTrace, Fs, lowHz, highHz, order);
            cachedKey = cacheKey;
        end

        timeUs = (0:(nTime - 1))' / Fs * 1e6;
        mask = t1:t2;
        filteredRms = sqrt(movmean(cachedFilteredTrace.^2, rmsWindow));
        pairTag = sprintf('Sequence %d | S%d - R%d | %.0f-%.0f Hz', ...
            selectedSeq, sourceLabels(selectedSrc), receiverLabels(selectedRcv), ...
            lowHz, highHz);

        cla(axTrace)
        plot(axTrace, timeUs(mask), rawTrace(mask), ...
            'Color', [0.70 0.70 0.70], 'LineWidth', 1)
        hold(axTrace, 'on')
        plot(axTrace, timeUs(mask), cachedFilteredTrace(mask), ...
            'Color', [0 0 0], 'LineWidth', 1.2)
        hold(axTrace, 'off')
        legend(axTrace, {'Raw', 'Filtered'}, 'Location', 'best')
        title(axTrace, pairTag)
        xlabel(axTrace, 'Time (microseconds)')
        ylabel(axTrace, 'Amplitude')
        grid(axTrace, 'on')
        axis(axTrace, 'tight')

        cla(axRms)
        plot(axRms, timeUs(mask), filteredRms(mask), ...
            'Color', [0.10 0.35 0.75], 'LineWidth', 1.2)
        title(axRms, sprintf('Moving RMS | Window %d samples', rmsWindow))
        xlabel(axRms, 'Time (microseconds)')
        ylabel(axRms, 'RMS amplitude')
        grid(axRms, 'on')
        axis(axRms, 'tight')

        lblStatus.FontColor = [0.15 0.45 0.15];
        lblStatus.Text = sprintf( ...
            ['Fs: %.3g MHz\nMATLAB indices: S%d, R%d\n' ...
             'File: %s'], ...
            Fs / 1e6, selectedSrc, selectedRcv, sequenceOrigins(selectedSeq));
    end

    function showInvalidSelection(message)
        cla(axTrace)
        cla(axRms)
        title(axTrace, 'Invalid selection')
        title(axRms, 'Invalid selection')
        lblStatus.FontColor = [0.65 0 0];
        lblStatus.Text = message;
    end
end

function filteredTrace = applyBandpassFilter(trace, Fs, lowFrequency, highFrequency, order)
% Design and apply a zero-phase Butterworth bandpass to one trace.

normalizedCutoffs = [lowFrequency, highFrequency] / (Fs / 2);
[b, a] = localButterworth(order, normalizedCutoffs, 'bandpass');
filteredTrace = zeroPhaseFilterPadded(b, a, trace(:));
end

function yOut = zeroPhaseFilterPadded(b, a, x)
% Forward-backward filtering with reflected endpoint padding.

x = x(:);
if numel(x) < 2
    yOut = x;
    return
end

nPad = min(3 * max(length(a), length(b)), numel(x) - 1);
prePad = 2 * x(1) - x((nPad + 1):-1:2);
postPad = 2 * x(end) - x((end - 1):-1:(end - nPad));
xPadded = [prePad; x; postPad];

yPadded = filter(b, a, xPadded);
yPadded = filter(b, a, flipud(yPadded));
yPadded = flipud(yPadded);
yOut = yPadded((nPad + 1):(end - nPad));
end

function [numerator, denominator] = localButterworth(order, cutoffs, passType)
% Digital Butterworth design without the Signal Processing Toolbox.
% Adapted from Jan Simon's BSD-licensed MATLAB implementation (2014).

warped = tan(cutoffs * pi / 2);
polesPrototype = exp((pi * 1i / (2 * order)) * ...
    ((2 + order - 1):2:(3 * order - 1)));
numPrototypePoles = length(polesPrototype);

switch lower(passType)
    case 'bandpass'
        gainAnalog = (warped(2) - warped(1)) ^ numPrototypePoles;
        halfBandwidthPoles = (warped(2) - warped(1)) * 0.5 * polesPrototype;
        poleOffsets = sqrt(halfBandwidthPoles .* halfBandwidthPoles - ...
            warped(1) * warped(2));
        analogPoles = [halfBandwidthPoles + poleOffsets, ...
            halfBandwidthPoles - poleOffsets];
        analogZeros = zeros(1, numPrototypePoles);
    otherwise
        error('checkSignals:UnknownFilterType', ...
            'Unsupported filter type: %s', passType)
end

% Bilinear transform followed by zero/pole/gain to polynomial conversion.
digitalPoles = (1 + analogPoles) ./ (1 - analogPoles);
digitalZeros = repmat(-1, size(digitalPoles));
digitalGain = real(gainAnalog * prod(1 - analogZeros) / prod(1 - analogPoles));
digitalZeros(1:length(analogZeros)) = ...
    (1 + analogZeros) ./ (1 - analogZeros);

numerator = digitalGain * real(poly(digitalZeros'));
denominator = real(poly(digitalPoles));
end
