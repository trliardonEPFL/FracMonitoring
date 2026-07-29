%% visualizeTrace_allPairs.m
% -----------------------------------------------------------------------------
% GEL - EPFL - 2026
%
% Load active acoustic data and inspect any source-receiver pair in a GUI.
% Source and receiver choices come from the dimensions of the loaded BIN data,
% not from the active-channel list in the JSON metadata. Consequently, every
% pair stored in the acoustic data is available in the viewer.
%
% Use this lightweight, geometry-independent viewer to inspect one stored
% source-receiver pair. It deliberately does not compute distances or create
% synthetic arrivals; use visualizeTrace.m for geometry-aware trace maps.
%
% The GUI provides controls for sequence, source, receiver, bandpass cutoffs,
% filter order, displayed sample range, and moving-RMS window length. Synthetic
% signals are deliberately not included.
% -----------------------------------------------------------------------------

%% Initialization

close all
clearvars
clc

filePath = matlab.desktop.editor.getActiveFilename;
scriptFolder = fileparts(filePath);
repoRoot = findParentWithFolders(scriptFolder, "src");
addpath(genpath(fullfile(repoRoot, "src")), '-begin')

%% Directories

experimentDirectory = findParentWithFolders(scriptFolder, ["Data","Figures","Setup","Scripts"]);
rawDataDirectory = fullfile(experimentDirectory, "Data", "Raw");
setupDirectory = fullfile(experimentDirectory, "Setup");

%% [USER INPUT] - Loading options

localPositionsPath = fullfile(setupDirectory, "plattens_local_map.xlsx");
plattenLocationsPath = fullfile(setupDirectory, "platten_locations.xlsx");
loadOptions = buildLoadOptions(localPositionsPath, plattenLocationsPath);

% Maximum total number of sequences to load.
maxNumSequences = 1e6;

%% [USER INPUT] - Filter options

% Intervals used to populate the low- and high-cutoff menus [Hz].
lowFreq = [1e4 5e5];
highFreq = [8e5 1.2e6];

% Number of values in each cutoff interval.
numFreq = 5;

% Initial Butterworth order and moving-RMS window [samples].
filterOrder = 4;
windowSamples = 80;

%% Load data and launch the viewer

[metadata, data] = getAcousticsData( ...
    rawDataDirectory, ...
    maxNumSequences, ...
    loadOptions{:});

if isempty(data) || size(data, 1) == 0
    error('visualizeTraceAllPairs:NoSequences', ...
        'No acoustic sequences were loaded from %s.', rawDataDirectory)
end

launchAllPairsViewer(metadata, data, lowFreq, highFreq, numFreq, filterOrder, windowSamples)

%% Local functions

function launchAllPairsViewer(metadata, data, lowFreq, highFreq, numFreq, filterOrderDefault, windowSamplesDefault)
lowVals = linspace(lowFreq(1), lowFreq(2), numFreq);
highVals = linspace(highFreq(1), highFreq(2), numFreq);

[nSeq, nTime, nSrc, nRcv] = size(data);
sourceLabels = 0:(nSrc - 1);
receiverLabels = 0:(nRcv - 1);

selectedSeq = 1;
selectedSrc = 1;
selectedRcv = 1;

% Cache the most recently filtered trace. Plot-only changes (time range and
% RMS window) then do not repeat the filtering operation.
cachedKey = [];
cachedFilteredTrace = [];

f = uifigure('Name', 'Acoustic Trace Viewer - All S-R Pairs', ...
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

lblPairCount = uilabel(f, ...
    'Position', [20 125 180 40], ...
    'Text', sprintf('%d sources x %d receivers\n%d available pairs', ...
        nSrc, nRcv, nSrc * nRcv));

lblStatus = uilabel(f, ...
    'Position', [20 55 190 55], ...
    'Text', '', ...
    'FontColor', [0.65 0 0], ...
    'WordWrap', 'on');

axTrace = uiaxes(f, 'Position', [230 385 1010 300]);
title(axTrace, 'Raw and filtered trace')
xlabel(axTrace, 'Time (\mu s)')
ylabel(axTrace, 'Amplitude')
grid(axTrace, 'on')

axRms = uiaxes(f, 'Position', [230 45 1010 280]);
title(axRms, 'Moving RMS of filtered trace')
xlabel(axRms, 'Time (\mu s)')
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

        Fs = getSamplingFrequency(metadata, selectedSeq);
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
            trace4d = reshape(rawTrace, [1 nTime 1 1]);
            filtered4d = bandpassFilter(trace4d, Fs, lowHz, highHz, order);
            cachedFilteredTrace = squeeze(filtered4d(1, :, 1, 1));
            cachedFilteredTrace = cachedFilteredTrace(:);
            cachedKey = cacheKey;
        end

        timeUs = (0:(nTime - 1))' / Fs * 1e6;
        mask = t1:t2;
        filteredRms = sqrt(movmean(cachedFilteredTrace.^2, rmsWindow));
        pairTag = sprintf('Sequence %d | S%d - R%d | %.0f-%.0f Hz', ...
            selectedSeq, sourceLabels(selectedSrc), receiverLabels(selectedRcv), lowHz, highHz);

        cla(axTrace)
        plot(axTrace, timeUs(mask), rawTrace(mask), ...
            'Color', [0.70 0.70 0.70], 'LineWidth', 1)
        hold(axTrace, 'on')
        plot(axTrace, timeUs(mask), cachedFilteredTrace(mask), ...
            'Color', [0 0 0], 'LineWidth', 1.2)
        hold(axTrace, 'off')
        legend(axTrace, {'Raw', 'Filtered'}, 'Location', 'best')
        title(axTrace, pairTag)
        xlabel(axTrace, 'Time (\mu s)')
        ylabel(axTrace, 'Amplitude')
        grid(axTrace, 'on')
        axis(axTrace, 'tight')

        cla(axRms)
        plot(axRms, timeUs(mask), filteredRms(mask), ...
            'Color', [0.10 0.35 0.75], 'LineWidth', 1.2)
        title(axRms, sprintf('Moving RMS | Window %d samples', rmsWindow))
        xlabel(axRms, 'Time (\mu s)')
        ylabel(axRms, 'RMS amplitude')
        grid(axRms, 'on')
        axis(axRms, 'tight')

        lblStatus.FontColor = [0.15 0.45 0.15];
        lblStatus.Text = sprintf('Fs: %.3g MHz\nData indices: source %d, receiver %d', ...
            Fs / 1e6, selectedSrc, selectedRcv);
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

function Fs = getSamplingFrequency(metadata, sequenceIndex)
meta = getSequenceMetadata(metadata, sequenceIndex);
Fs = double(meta.ActiveAcoustic.SamplingFrequency_MHz_) * 1e6;

if ~(isscalar(Fs) && isfinite(Fs) && Fs > 0)
    error('visualizeTraceAllPairs:InvalidSamplingFrequency', ...
        'Sequence %d has an invalid sampling frequency.', sequenceIndex)
end
end

function meta = getSequenceMetadata(metadata, sequenceIndex)
if isstruct(metadata) && isscalar(metadata)
    meta = metadata;
    return
end

for iMeta = 1:numel(metadata)
    sequenceRange = metadata(iMeta).sequences;
    if sequenceIndex >= sequenceRange(1) && sequenceIndex <= sequenceRange(2)
        meta = metadata(iMeta);
        return
    end
end

error('visualizeTraceAllPairs:MissingSequenceMetadata', ...
    'Could not match sequence %d to its acquisition metadata.', sequenceIndex)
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
    error('visualizeTraceAllPairs:IncompleteSetupFiles', ...
        ['Found only one geometry setup file. Provide both "%s" and "%s", ' ...
         'or remove both to use JSON-only loading.'], ...
        localPositionsPath, plattenLocationsPath)
end
end

function parentDir = findParentWithFolders(startDir, requiredFolderNames)
requiredFolderNames = string(requiredFolderNames(:));
currentDir = string(startDir);

while true
    hasAllFolders = true;
    for iFolder = 1:numel(requiredFolderNames)
        if ~isfolder(fullfile(currentDir, requiredFolderNames(iFolder)))
            hasAllFolders = false;
            break
        end
    end

    if hasAllFolders
        parentDir = char(currentDir);
        return
    end

    nextDir = string(fileparts(currentDir));
    if nextDir == currentDir
        error('visualizeTraceAllPairs:ParentNotFound', ...
            'Could not find a parent directory containing: %s', ...
            strjoin(requiredFolderNames, ', '))
    end
    currentDir = nextDir;
end
end
