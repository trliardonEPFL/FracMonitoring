%% visualizeTraceImage.m
% -----------------------------------------------------------------------------
% GEL - EPFL - 2026
%
% Purpose
%   This script loads active acoustic data and opens an interactive viewer
%   showing filtered source-distance signal images.
%
% Use this viewer when a colour image is more useful than individual wiggle
% traces for comparing arrivals across receivers. For trace and RMS views,
% use visualizeTrace.m or visualizeTrace_exploration.m instead.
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
%        - inspect the filtered signal as a 2D amplitude image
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

%% Load all acoustic sequences

maxNumSequences = 1e6;
[metadata, data] = getAcousticsData( ...
    rawDataDirectory, ...
    maxNumSequences, ...
    loadOptions{:});

numSequences = size(data, 1);
if numSequences == 0
    error('visualizeTraceImage:NoSequences', 'No acoustic sequences were loaded from %s.', rawDataDirectory)
end

FsAll = arrayfun(@(idx) getSamplingFrequency(metadata, idx), 1:numSequences);
if any(abs(FsAll - FsAll(1)) > eps(FsAll(1)))
    error('visualizeTraceImage:SamplingFrequencyMismatch', ...
        'Loaded sequences do not all share the same sampling frequency. Split the inspection by acquisition settings.')
end

Fs = FsAll(1);

%% Launch viewer

launchTraceImageViewer(metadata, data, lowFreq, highFreq, numFreq, Fs, order)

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

error('visualizeTraceImage:MissingSequenceMetadata', ...
    'Could not match sequence %d to its acquisition metadata.', sequenceIndex)
end

function [sourceIndices, receiverIndices, sourceLabels, receiverLabels] = getActiveChannelSelection(metadata, sequenceIndex, nSrc, nRcv)
meta = getSequenceMetadata(metadata, sequenceIndex);
transducers = meta.myTransducers;

sourceChannels = double(transducers.channel(transducers.type == 'S'));
receiverChannels = double(transducers.channel(transducers.type == 'R'));

[sourceIndices, sourceLabels] = mapChannelsToDataIndices(sourceChannels, nSrc, 'visualizeTraceImage:SourceChannelOutOfRange');
[receiverIndices, receiverLabels] = mapChannelsToDataIndices(receiverChannels, nRcv, 'visualizeTraceImage:ReceiverChannelOutOfRange');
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

function launchTraceImageViewer(metadata, data, lowFreq, highFreq, numFreq, Fs, order)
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

f = uifigure('Name', 'Filtered Trace Image Viewer', 'Position', [100 100 1180 760]);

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
sourceSlider = uislider(f, ...
    'Position', [20 600 200 3], ...
    'Limits', [1 max(1, numel(sourceLabels))], ...
    'Value', 1);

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

uilabel(f, 'Position', [20 325 80 22], 'Text', 'Colormap');
ddColormap = uidropdown(f, ...
    'Items', {'gray', 'hot', 'parula'}, ...
    'Value', 'gray', ...
    'Position', [100 325 100 22]);

uilabel(f, 'Position', [20 285 80 22], 'Text', 'Color limit');
ddColorLimit = uidropdown(f, ...
    'Items', {'symmetric', 'auto', 'percentile'}, ...
    'Value', 'symmetric', ...
    'Position', [100 285 100 22]);

axImage = uiaxes(f, 'Position', [260 60 840 640]);
title(axImage, 'Filtered signal image')
xlabel(axImage, 'Time (\mus)')
ylabel(axImage, 'Receiver sorted by distance')

sourceSlider.ValueChangedFcn = @(~, ~) updatePlot();
sldLow.ValueChangedFcn = @(~, ~) updatePlot();
sldHigh.ValueChangedFcn = @(~, ~) updatePlot();
edtStart.ValueChangedFcn = @(~, ~) updatePlot();
edtEnd.ValueChangedFcn = @(~, ~) updatePlot();
ddNormalize.ValueChangedFcn = @(~, ~) updatePlot();
ddColormap.ValueChangedFcn = @(~, ~) updatePlot();
ddColorLimit.ValueChangedFcn = @(~, ~) updatePlot();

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
        numSources = max(1, numel(sourceLabels));
        sourceSlider.Limits = [1 numSources];
        sourceSlider.MajorTicks = 1:numSources;

        if isempty(sourceLabels)
            sourceSlider.MajorTickLabels = {'1'};
            sourceSlider.Value = 1;
            lblSource.Text = 'No active source';
            return;
        end

        sourceSlider.MajorTickLabels = cellstr(compose('S%d', sourceLabels));
        selectedSourceRow = min(max(1, selectedSourceRow), numel(sourceLabels));
        sourceSlider.Value = selectedSourceRow;
        lblSource.Text = sprintf('Selected: S%d', sourceLabels(selectedSourceRow));
    end

    function updatePlot()
        if isempty(activeSourceIndices) || isempty(activeReceiverIndices)
            cla(axImage);
            title(axImage, 'No active source/receiver channels found in metadata');
            lblSource.Text = 'No active source';
            return;
        end

        selectedSourceRow = min(max(1, round(sourceSlider.Value)), numel(activeSourceIndices));
        sourceSlider.Value = selectedSourceRow;
        lblSource.Text = sprintf('Selected: S%d', sourceLabels(selectedSourceRow));

        lowIdx = round(sldLow.Value);
        highIdx = round(sldHigh.Value);
        t1 = max(1, round(edtStart.Value));
        t2 = min(nTime, round(edtEnd.Value));
        normalizeMode = lower(string(ddNormalize.Value));
        colorLimitMode = lower(string(ddColorLimit.Value));

        if t1 >= t2
            cla(axImage);
            title(axImage, 'Invalid time window');
            return;
        end

        if lowVals(lowIdx) >= highVals(highIdx)
            cla(axImage);
            title(axImage, 'Invalid frequency range');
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

        plotSignalImage(axImage, filtTraces, timeUsAll, timeMask, receiverLabelsSorted, receiverDistances, ...
            normalizeMode, colorLimitMode, string(ddColormap.Value), ...
            sprintf('Filtered | Seq %d | Source S%d | %.0f - %.0f Hz', ...
                selectedSeq, sourceLabel, lowVals(lowIdx), highVals(highIdx)));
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

function plotSignalImage(ax, traces, timeUs, timeMask, receiverLabels, receiverDistances, normalizeMode, colorLimitMode, colormapName, plotTitle)
timeUs = timeUs(timeMask);
traces = traces(:, timeMask);
tracesScaled = normalizeTraces(traces, normalizeMode);

cla(ax);
imagesc(ax, timeUs, 1:size(tracesScaled, 1), tracesScaled)
set(ax, 'YDir', 'normal')
set(ax, 'YTick', 1:size(tracesScaled, 1))
set(ax, 'YTickLabel', compose('R%d | %.4g mm', receiverLabels(:), 1e3 * receiverDistances(:)))
xlabel(ax, 'Time (\mus)')
ylabel(ax, 'Receiver sorted by distance')
title(ax, plotTitle)
axis(ax, 'tight')
colormap(ax, char(colormapName))
colorbar(ax)
applyColorLimits(ax, tracesScaled, colorLimitMode)
end

function tracesScaled = normalizeTraces(traces, normalizeMode)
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
        error('visualizeTraceImage:UnknownNormalizeMode', ...
            'Unknown normalization mode "%s".', normalizeMode)
end
end

function applyColorLimits(ax, traces, colorLimitMode)
finiteValues = traces(isfinite(traces));
if isempty(finiteValues)
    return;
end

switch colorLimitMode
    case "symmetric"
        maxAbs = max(abs(finiteValues));
        if maxAbs == 0
            maxAbs = 1;
        end
        caxis(ax, [-maxAbs maxAbs])
    case "percentile"
        limitValues = prctile(finiteValues, [2 98]);
        if limitValues(1) == limitValues(2)
            delta = max(abs(limitValues(1)), 1);
            limitValues = limitValues + [-delta delta];
        end
        caxis(ax, limitValues)
    case "auto"
        caxis(ax, 'auto')
    otherwise
        error('visualizeTraceImage:UnknownColorLimitMode', ...
            'Unknown color limit mode "%s".', colorLimitMode)
end
end

function traces = ensureTraceMatrix(traces, numReceivers)
if size(traces, 1) ~= numReceivers
    traces = reshape(traces, numReceivers, []);
end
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
    error('visualizeTraceImage:SourceGeometryIndexOutOfRange', ...
        'Computed source geometry index %d is out of range.', sourceObjectIndex)
end

if any(receiverObjectIndices < 1) || any(receiverObjectIndices > size(xyzTransd, 1))
    error('visualizeTraceImage:ReceiverGeometryIndexOutOfRange', ...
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
    error('visualizeTraceImage:IncompleteSetupFiles', ...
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
