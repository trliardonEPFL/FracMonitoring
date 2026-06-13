% filterSignals.m
%
% Load all available acoustic sequences, filter them on a frequency grid,
% and inspect one selected sequence interactively without saving outputs.

%% Initialization

close all
clearvars
clc

% Add all subfolders to the path
filePath = matlab.desktop.editor.getActiveFilename;
scriptFolder = fileparts(filePath);
repoRoot = findParentWithFolders(scriptFolder, ["src"]);
addpath(genpath(fullfile(repoRoot, "src")), '-begin')

clear filePath repoRoot

%% Directories and data

% Data used for the testing, outside of the git (several gb)
experimentDirectory = findParentWithFolders(scriptFolder, ["Data","Figures","Setup","Scripts"]);
dataDirectory = fullfile(experimentDirectory, "Data");
rawDataDirectory = fullfile(dataDirectory, "Raw");
setupDirectory = fullfile(experimentDirectory, "Setup");

localPositionsPath = fullfile(setupDirectory, "plattens_local_map.xlsx");
plattenLocationsPath = fullfile(setupDirectory, "platten_locations.xlsx");

assert(isfile(localPositionsPath), "Local positions file not found: %s", localPositionsPath);
assert(isfile(plattenLocationsPath), "Platten locations file not found: %s", plattenLocationsPath);

%% Filter options

% Define the frequencies for filtering the signal
lowFreq = [1e5 2e5];
highFreq = [8e5 1.2e6];
numFreq = 5; % Number of frequencies in the frequency interval (minimum 2)
order = 4;

% Number of datapoints with electro-magnetic noise at the beginning
endnoise = 800;

%% Load all acoustic sequences

maxNumSequences = 1e6;
[metadata, data] = getAcousticsData( ...
    rawDataDirectory, ...
    maxNumSequences, ...
    "localPositionsFile", localPositionsPath, ...
    "plattenLocationsFile", plattenLocationsPath);

numSequences = size(data, 1);
if numSequences == 0
    error('filterSignals:NoSequences', 'No acoustic sequences were loaded from %s.', rawDataDirectory)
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

FsAll = arrayfun(@(idx) getSamplingFrequency(metadata, idx), 1:numSequences);
if any(abs(FsAll - FsAll(1)) > eps(FsAll(1)))
    error('filterSignals:SamplingFrequencyMismatch', ...
        'Loaded sequences do not all share the same sampling frequency. Split the inspection by acquisition settings.')
end

Fs = FsAll(1);

%% Filter

% Build the full filter grid once so each sequence can be inspected quickly
dataFiltGrid = gridFilter(data, lowFreq, highFreq, numFreq, Fs, order);

%% Inspect selected sequence

launchSequenceViewer(data, dataFiltGrid, lowFreq, highFreq, numFreq, endnoise)

%% Local functions

function Fs = getSamplingFrequency(metadata, sequenceIndex)
    if isstruct(metadata) && isscalar(metadata)
        Fs = metadata.ActiveAcoustic.SamplingFrequency_MHz_ * 1e6;
        return;
    end

    for imeta = 1:numel(metadata)
        seqRange = metadata(imeta).sequences;
        if sequenceIndex >= seqRange(1) && sequenceIndex <= seqRange(2)
            Fs = metadata(imeta).ActiveAcoustic.SamplingFrequency_MHz_ * 1e6;
            return;
        end
    end

    error('filterSignals:MissingSequenceMetadata', ...
        'Could not match sequence %d to its acquisition metadata.', sequenceIndex)
end

function launchSequenceViewer(data, dataFiltGrid, lowFreq, highFreq, numFreq, endnoise)
    lowVals = linspace(lowFreq(1), lowFreq(2), numFreq);
    highVals = linspace(highFreq(1), highFreq(2), numFreq);

    [nSeq, nTime, nSrc, nRcv] = size(data);

    selectedSeq = 1;
    selectedSrc = 1;
    selectedRcv = 1;

    f = uifigure('Name', 'Acoustic Signal Viewer', 'Position', [100 100 1150 640]);

    sequenceItems = compose('Sequence %d', 1:nSeq);
    uilabel(f, 'Position', [20 585 90 22], 'Text', 'Sequence');
    uidropdown(f, ...
        'Items', sequenceItems, ...
        'ItemsData', 1:nSeq, ...
        'Value', selectedSeq, ...
        'Position', [20 560 120 22], ...
        'ValueChangedFcn', @(src, ~) updateSequence(src.Value));

    uitSrc = uitable(f, 'Data', num2cell((0:nSrc-1)'), 'ColumnName', {"Source"}, ...
        'Position', [20 300 100 240], 'ColumnEditable', false, 'CellSelectionCallback', @updateFromTables);

    uitRcv = uitable(f, 'Data', num2cell((0:nRcv-1)'), 'ColumnName', {"Receiver"}, ...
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
        selectedSeq = value;
        updatePlot();
    end

    function updatePlot()
        is = selectedSrc;
        ir = selectedRcv;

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

        yRaw = squeeze(data(selectedSeq, :, is, ir));
        yFilt = squeeze(dataFiltGrid{lowIdx, highIdx}(selectedSeq, :, is, ir));

        plot(ax, t1:t2, yRaw(t1:t2), 'Color', [0.8 0.8 0.8]); hold(ax, 'on');
        plot(ax, t1:t2, yFilt(t1:t2), 'k'); hold(ax, 'off');
        legend(ax, {'Raw', 'Filtered'});
        title(ax, sprintf('Seq %d | S%d - R%d | %.0f - %.0f Hz', ...
            selectedSeq, is-1, ir-1, lowVals(lowIdx), highVals(highIdx)))
    end

    function updateFromTables(src, event)
        if isempty(event.Indices)
            return;
        end

        row = event.Indices(1);
        if src == uitSrc
            selectedSrc = row;
        elseif src == uitRcv
            selectedRcv = row;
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

        rawSeq = squeeze(data(selectedSeq, :, :, :));
        filtSeq = squeeze(dataFiltGrid{lowIdx, highIdx}(selectedSeq, :, :, :));

        hRaw = figure('Name', sprintf('Signal strength raw - sequence %d', selectedSeq));
        signal_strength(rawSeq, 1, hRaw);

        hRawNoNoise = figure('Name', sprintf('Signal strength raw without early noise - sequence %d', selectedSeq));
        signal_strength(rawSeq, endnoise, hRawNoNoise);

        hFilt = figure('Name', sprintf('Signal strength filtered - sequence %d', selectedSeq));
        signal_strength(filtSeq, 1, hFilt);

        hFiltNoNoise = figure('Name', sprintf('Signal strength filtered without early noise - sequence %d', selectedSeq));
        signal_strength(filtSeq, endnoise, hFiltNoNoise);
    end
end
