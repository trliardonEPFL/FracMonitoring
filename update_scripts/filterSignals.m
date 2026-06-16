%% filterSignals.m
% -----------------------------------------------------------------------------
% GEL - EPFL - 2026
%
% Purpose
%   This script helps inspect active acoustic signals and tune bandpass
%   filtering parameters interactively before using them in a processing
%   workflow.
%
% Workflow
%   1) Locate the experiment folders and shared source code
%   2) Load all active acoustic sequences from Data/Raw
%   3) Read the active source / receiver configuration from the metadata
%   4) Open an interactive viewer for one selected acquisition sequence
%   5) Let the user:
%        - choose the sequence to inspect
%        - choose the active source and receiver pair
%        - scan low / high cutoff frequencies
%        - inspect raw versus filtered traces
%        - display source-receiver strength maps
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
%
% Notes
%   - This script is for interactive inspection only.
%   - Filtering is applied sequence by sequence when viewed.
%   - Only the active source / receiver channels defined in the metadata are
%     shown in the GUI and in the strength maps.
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

% By default the script looks for the two Excel setup files below.
% If both files exist, the script uses the current geometry-aware loading:
%   getAcousticsData(..., ...
%       "localPositionsFile", localPositionsPath, ...
%       "plattenLocationsFile", plattenLocationsPath)
%
% If neither file exists, the script falls back automatically to the legacy
% JSON-only loading:
%   getAcousticsData(rawDataDirectory, maxNumSequences)
%
% You normally only need to edit these filenames if your setup files have a
% different name. To force the legacy mode, remove or rename both files.
localPositionsPath = fullfile(setupDirectory, "plattens_local_map.xlsx");
plattenLocationsPath = fullfile(setupDirectory, "platten_locations.xlsx");
loadOptions = buildLoadOptions(localPositionsPath, plattenLocationsPath);

%% [USER INPUT] - Filter options

% Low cutoff frequency interval [Hz]
lowFreq = [1e5 2e5];

% High cutoff frequency interval [Hz]
highFreq = [8e5 1.2e6];

% Number of tested values in each interval
numFreq = 5;

% Butterworth filter order
order = 4;

% Number of first samples ignored in the "without early noise" strength map
endnoise = 800;

%% Load all acoustic sequences

% Increase or decrease this value if only part of the dataset should be loaded.
maxNumSequences = 1e6;
[metadata, data] = getAcousticsData( ...
    rawDataDirectory, ...
    maxNumSequences, ...
    loadOptions{:});

numSequences = size(data, 1);
if numSequences == 0
    error('filterSignals:NoSequences', 'No acoustic sequences were loaded from %s.', rawDataDirectory)
end

FsAll = arrayfun(@(idx) getSamplingFrequency(metadata, idx), 1:numSequences);
if any(abs(FsAll - FsAll(1)) > eps(FsAll(1)))
    error('filterSignals:SamplingFrequencyMismatch', ...
        'Loaded sequences do not all share the same sampling frequency. Split the inspection by acquisition settings.')
end

Fs = FsAll(1);

%% Inspect selected sequence

launchSequenceViewer(metadata, data, lowFreq, highFreq, numFreq, endnoise, Fs, order)

%% Local functions

function Fs = getSamplingFrequency(metadata, sequenceIndex)
meta = getSequenceMetadata(metadata, sequenceIndex);
Fs = meta.ActiveAcoustic.SamplingFrequency_MHz_ * 1e6;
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

error('filterSignals:MissingSequenceMetadata', ...
    'Could not match sequence %d to its acquisition metadata.', sequenceIndex)
end

function [sourceIndices, receiverIndices, sourceLabels, receiverLabels] = getActiveChannelSelection(metadata, sequenceIndex, nSrc, nRcv)
meta = getSequenceMetadata(metadata, sequenceIndex);
transducers = meta.myTransducers;

sourceChannels = double(transducers.channel(transducers.type == 'S'));
receiverChannels = double(transducers.channel(transducers.type == 'R'));

[sourceIndices, sourceLabels] = mapChannelsToDataIndices(sourceChannels, nSrc, 'filterSignals:SourceChannelOutOfRange');
[receiverIndices, receiverLabels] = mapChannelsToDataIndices(receiverChannels, nRcv, 'filterSignals:ReceiverChannelOutOfRange');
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

function launchSequenceViewer(metadata, data, lowFreq, highFreq, numFreq, endnoise, Fs, order)
lowVals = linspace(lowFreq(1), lowFreq(2), numFreq);
highVals = linspace(highFreq(1), highFreq(2), numFreq);

[nSeq, nTime, nSrc, nRcv] = size(data);

selectedSeq = 1;
selectedSrcRow = 1;
selectedRcvRow = 1;
[activeSourceIndices, activeReceiverIndices, sourceLabels, receiverLabels] = ...
    getActiveChannelSelection(metadata, selectedSeq, nSrc, nRcv);
cachedFilteredSeq = selectedSeq;
cachedFiltGrid = gridFilter(data(selectedSeq, :, :, :), lowFreq, highFreq, numFreq, Fs, order);

f = uifigure('Name', 'Acoustic Signal Viewer', 'Position', [100 100 1150 640]);

sequenceItems = compose('Sequence %d', 1:nSeq);
uilabel(f, 'Position', [20 585 90 22], 'Text', 'Sequence');
uidropdown(f, ...
    'Items', sequenceItems, ...
    'ItemsData', 1:nSeq, ...
    'Value', selectedSeq, ...
    'Position', [20 560 120 22], ...
    'ValueChangedFcn', @(src, ~) updateSequence(src.Value));

uitSrc = uitable(f, 'Data', num2cell(sourceLabels(:)), 'ColumnName', {"Source"}, ...
    'Position', [20 300 100 240], 'ColumnEditable', false, 'CellSelectionCallback', @updateFromTables);

uitRcv = uitable(f, 'Data', num2cell(receiverLabels(:)), 'ColumnName', {"Receiver"}, ...
    'Position', [20 30 100 240], 'ColumnEditable', false, 'CellSelectionCallback', @updateFromTables);

uilabel(f, 'Position', [170 560 100 22], 'Text', 'Low freq (Hz)');
sldLow = uislider(f, 'Position', [270 570 220 3], 'Limits', [1 numFreq], 'Value', 1);
sldLow.MajorTicks = 1:numFreq;
sldLow.MajorTickLabels = compose('%.0f', lowVals);

uilabel(f, 'Position', [520 560 100 22], 'Text', 'High freq (Hz)');
sldHigh = uislider(f, 'Position', [620 570 220 3], 'Limits', [1 numFreq], 'Value', numFreq);
sldHigh.MajorTicks = 1:numFreq;
sldHigh.MajorTickLabels = compose('%.0f', highVals);

uilabel(f, 'Position', [170 520 80 22], 'Text', 'Start idx');
edtStart = uieditfield(f, 'numeric', 'Position', [250 520 80 22], 'Value', 1);

uilabel(f, 'Position', [350 520 80 22], 'Text', 'End idx');
edtEnd = uieditfield(f, 'numeric', 'Position', [430 520 80 22], 'Value', nTime);

uibutton(f, ...
    'push', ...
    'Text', 'Show strength maps', ...
    'Position', [540 518 140 26], ...
    'ButtonPushedFcn', @(~, ~) showStrengthMaps());

ax = uiaxes(f, 'Position', [170 30 940 460]);
title(ax, 'Signal Comparison')
xlabel(ax, 'Sample index')
ylabel(ax, 'Amplitude')

sldLow.ValueChangedFcn = @(~, ~) updatePlot();
sldHigh.ValueChangedFcn = @(~, ~) updatePlot();
edtStart.ValueChangedFcn = @(~, ~) updatePlot();
edtEnd.ValueChangedFcn = @(~, ~) updatePlot();

updatePlot();

    function updateSequence(value)
        previousSourceLabel = [];
        previousReceiverLabel = [];

        if ~isempty(sourceLabels) && selectedSrcRow <= numel(sourceLabels)
            previousSourceLabel = sourceLabels(selectedSrcRow);
        end

        if ~isempty(receiverLabels) && selectedRcvRow <= numel(receiverLabels)
            previousReceiverLabel = receiverLabels(selectedRcvRow);
        end

        selectedSeq = value;
        [activeSourceIndices, activeReceiverIndices, sourceLabels, receiverLabels] = ...
            getActiveChannelSelection(metadata, selectedSeq, nSrc, nRcv);
        uitSrc.Data = num2cell(sourceLabels(:));
        uitRcv.Data = num2cell(receiverLabels(:));

        selectedSrcRow = findMatchingRow(sourceLabels, previousSourceLabel);
        selectedRcvRow = findMatchingRow(receiverLabels, previousReceiverLabel);
        updatePlot();
    end

    function updatePlot()
        if isempty(activeSourceIndices) || isempty(activeReceiverIndices)
            cla(ax);
            title(ax, 'No active source/receiver channels found in metadata');
            return;
        end

        selectedSrcRow = min(selectedSrcRow, numel(activeSourceIndices));
        selectedRcvRow = min(selectedRcvRow, numel(activeReceiverIndices));

        lowIdx = round(sldLow.Value);
        highIdx = round(sldHigh.Value);
        t1 = max(1, round(edtStart.Value));
        t2 = min(nTime, round(edtEnd.Value));

        if t1 >= t2
            cla(ax);
            title(ax, 'Invalid time window');
            return;
        end

        if lowVals(lowIdx) >= highVals(highIdx)
            cla(ax);
            title(ax, 'Invalid frequency range');
            return;
        end

        dataSrc = activeSourceIndices(selectedSrcRow);
        dataRcv = activeReceiverIndices(selectedRcvRow);
        sourceLabel = sourceLabels(selectedSrcRow);
        receiverLabel = receiverLabels(selectedRcvRow);

        dataFiltGrid = getFilteredGridForSequence(selectedSeq);
        yRaw = squeeze(data(selectedSeq, :, dataSrc, dataRcv));
        yFilt = squeeze(dataFiltGrid{lowIdx, highIdx}(1, :, dataSrc, dataRcv));

        plot(ax, t1:t2, yRaw(t1:t2), 'Color', [0.8 0.8 0.8]); hold(ax, 'on');
        plot(ax, t1:t2, yFilt(t1:t2), 'k'); hold(ax, 'off');
        legend(ax, {'Raw', 'Filtered'});
        title(ax, sprintf('Seq %d | S%d - R%d | %.0f - %.0f Hz', ...
            selectedSeq, sourceLabel, receiverLabel, lowVals(lowIdx), highVals(highIdx)))
    end

    function updateFromTables(src, event)
        if isempty(event.Indices)
            return;
        end

        row = event.Indices(1);
        if src == uitSrc
            selectedSrcRow = row;
        elseif src == uitRcv
            selectedRcvRow = row;
        end

        updatePlot();
    end

    function showStrengthMaps()
        lowIdx = round(sldLow.Value);
        highIdx = round(sldHigh.Value);

        if lowVals(lowIdx) >= highVals(highIdx)
            uialert(f, 'Select a valid frequency band before opening the strength maps.', 'Invalid frequency range');
            return;
        end

        rawSeq = extractSequenceCube(data, selectedSeq, activeSourceIndices, activeReceiverIndices);
        dataFiltGrid = getFilteredGridForSequence(selectedSeq);
        filtSeq = extractSequenceCube(dataFiltGrid{lowIdx, highIdx}, 1, activeSourceIndices, activeReceiverIndices);

        hRaw = figure('Name', sprintf('Signal strength raw - sequence %d', selectedSeq));
        signal_strength(rawSeq, 1, hRaw);
        applyStrengthAxisLabels(hRaw, sourceLabels, receiverLabels);

        hRawNoNoise = figure('Name', sprintf('Signal strength raw without early noise - sequence %d', selectedSeq));
        signal_strength(rawSeq, endnoise, hRawNoNoise);
        applyStrengthAxisLabels(hRawNoNoise, sourceLabels, receiverLabels);

        hFilt = figure('Name', sprintf('Signal strength filtered - sequence %d', selectedSeq));
        signal_strength(filtSeq, 1, hFilt);
        applyStrengthAxisLabels(hFilt, sourceLabels, receiverLabels);

        hFiltNoNoise = figure('Name', sprintf('Signal strength filtered without early noise - sequence %d', selectedSeq));
        signal_strength(filtSeq, endnoise, hFiltNoNoise);
        applyStrengthAxisLabels(hFiltNoNoise, sourceLabels, receiverLabels);
    end

    function dataFiltGrid = getFilteredGridForSequence(sequenceIndex)
        if isequal(cachedFilteredSeq, sequenceIndex) && ~isempty(cachedFiltGrid)
            dataFiltGrid = cachedFiltGrid;
            return;
        end

        % Sequences are independent acquisitions, so filter only the one being viewed.
        cachedFiltGrid = gridFilter(data(sequenceIndex, :, :, :), lowFreq, highFreq, numFreq, Fs, order);
        cachedFilteredSeq = sequenceIndex;
        dataFiltGrid = cachedFiltGrid;
    end
end

function applyStrengthAxisLabels(figHandle, sourceLabels, receiverLabels)
figure(figHandle);
ax = gca;
ax.XTick = 1:numel(receiverLabels);
ax.XTickLabel = compose('%d', receiverLabels);
ax.YTick = 1:numel(sourceLabels);
ax.YTickLabel = compose('%d', sourceLabels);
end

function dataCube = extractSequenceCube(data, sequenceIndex, sourceIndices, receiverIndices)
dataCube = permute(data(sequenceIndex, :, sourceIndices, receiverIndices), [2 3 4 1]);
end

function rowIndex = findMatchingRow(labels, targetLabel)
if isempty(labels)
    rowIndex = 1;
    return;
end

if isempty(targetLabel)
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
    error('filterSignals:IncompleteSetupFiles', ...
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
        return
    end

    nextDir = string(fileparts(currentDir));
    if nextDir == currentDir
        error("Could not find a parent directory containing: %s", strjoin(requiredFolderNames, ", "));
    end

    currentDir = nextDir;
end
end
