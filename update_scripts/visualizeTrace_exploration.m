%% visualizeTrace_exploration.m
% -----------------------------------------------------------------------------
% GEL - EPFL - 2026
%
% Purpose
%   This script loads active acoustic data and opens an interactive viewer
%   showing source-distance trace maps for filtered signals, moving RMS
%   intensity, and synthetic wavelet overlays for exploration.
%
% Use this viewer for exploratory velocity and acquisition-geometry work.
% It extends visualizeTrace.m with receiver/source sorting, face-aware
% styling, moving-RMS views, and selectable Ricker or Morlet synthetics.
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
%        - inspect filtered traces and moving-RMS intensity side by side
%        - overlay onset-aligned synthetic Ricker or Morlet arrivals using a
%          trial Vp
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
lowFreq = [1e4 5e5];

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

%% Local functions

function Fs = getSamplingFrequency(metadata, sequenceIndex)
meta = getSequenceMetadata(metadata, sequenceIndex);
Fs = meta.ActiveAcoustic.SamplingFrequency_MHz_ * 1e6;
end

function freqHz = getDefaultExcitationFrequency(metadata, sequenceIndex)
meta = getSequenceMetadata(metadata, sequenceIndex);

freqHz = getNestedNumericValue(meta.jsonheader, { ...
    "ActiveAcousticInfos.ExcitationFrequency_kHz_", ...
    "ActiveAcousticInfos.ExcitationFrequency_Hz_", ...
    "Active acoustic infos.Excitation frequency [kHz]", ...
    "Active acoustic infos.Excitation frequency [Hz]"});

if isnan(freqHz)
    freqHz = searchStructForNumericField(meta.jsonheader, ["excitation","frequency"]);
end

if isnan(freqHz) || freqHz <= 0
    freqHz = 250e3;
    return;
end

if freqHz < 1e4
    freqHz = freqHz * 1e3;
end
end

function amplitude = getDefaultSourceAmplitude(metadata, sequenceIndex)
meta = getSequenceMetadata(metadata, sequenceIndex);

amplitude = getNestedNumericValue(meta.jsonheader, { ...
    "ActiveAcousticInfos.SourceAmplitude_V_", ...
    "Active acoustic infos.Source amplitude [V]"});

if isnan(amplitude)
    amplitude = searchStructForNumericField(meta.jsonheader, ["source","amplitude"]);
end

if isnan(amplitude)
    amplitude = 1;
end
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

function [sourceIndices, receiverIndices, sourceLabels, receiverLabels, sourceIsShear, receiverIsShear] = getActiveChannelSelection(metadata, sequenceIndex, nSrc, nRcv)
meta = getSequenceMetadata(metadata, sequenceIndex);
transducers = meta.myTransducers;

sourceChannels = double(transducers.channel(transducers.type == 'S'));
receiverChannels = double(transducers.channel(transducers.type == 'R'));
sourceWaveMode = logical(transducers.wave_mode(transducers.type == 'S'));
receiverWaveMode = logical(transducers.wave_mode(transducers.type == 'R'));

[sourceIndices, sourceLabels] = mapChannelsToDataIndices(sourceChannels, nSrc, 'visualizeTrace:SourceChannelOutOfRange');
[receiverIndices, receiverLabels] = mapChannelsToDataIndices(receiverChannels, nRcv, 'visualizeTrace:ReceiverChannelOutOfRange');
[~, sourceOrder] = ismember(sourceLabels, reshape(sourceChannels, 1, []));
[~, receiverOrder] = ismember(receiverLabels, reshape(receiverChannels, 1, []));
sourceIsShear = reshape(sourceWaveMode(sourceOrder), 1, []);
receiverIsShear = reshape(receiverWaveMode(receiverOrder), 1, []);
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

function launchTraceViewer(metadata, data, lowFreq, highFreq, numFreq, Fs, order, windowSamplesDefault)
lowVals = linspace(lowFreq(1), lowFreq(2), numFreq);
highVals = linspace(highFreq(1), highFreq(2), numFreq);

[nSeq, nTime, nSrc, nRcv] = size(data);
timeUsAll = (0:nTime-1) / Fs * 1e6;

selectedSeq = 1;
viewMode = "source";
selectedSourceRow = 1;
selectedReceiverRow = 1;
cachedFilteredSeq = [];
cachedFiltGrid = [];
sortMode = "distance";

[activeSourceIndices, activeReceiverIndices, sourceLabels, receiverLabels, sourceIsShear, receiverIsShear] = ...
    getActiveChannelSelection(metadata, selectedSeq, nSrc, nRcv);
defaultExcitationHz = getDefaultExcitationFrequency(metadata, selectedSeq);
defaultSourceAmplitude = getDefaultSourceAmplitude(metadata, selectedSeq);

f = uifigure('Name', 'Trace Distance Viewer', 'Position', [100 100 1460 760]);

sequenceItems = compose('Sequence %d', 1:nSeq);
uilabel(f, 'Position', [20 710 90 22], 'Text', 'Sequence');
uidropdown(f, ...
    'Items', sequenceItems, ...
    'ItemsData', 1:nSeq, ...
    'Value', selectedSeq, ...
    'Position', [20 685 130 22], ...
    'ValueChangedFcn', @(src, ~) updateSequence(src.Value));

uilabel(f, 'Position', [20 640 110 22], 'Text', 'Selection');
lblSelection = uilabel(f, 'Position', [20 615 180 22], 'Text', '');
ddSelection = uidropdown(f, ...
    'Items', {'Source 1'}, ...
    'ItemsData', 1, ...
    'Value', 1, ...
    'Position', [20 585 130 22]);

uilabel(f, 'Position', [20 555 100 22], 'Text', 'View mode');
ddViewMode = uidropdown(f, ...
    'Items', {'Source -> receivers', 'Receiver -> sources'}, ...
    'ItemsData', {'source', 'receiver'}, ...
    'Value', 'source', ...
    'Position', [20 530 160 22]);

uilabel(f, 'Position', [20 500 100 22], 'Text', 'Low freq (Hz)');
ddLow = uidropdown(f, ...
    'Items', cellstr(compose('%.0f', lowVals)), ...
    'ItemsData', num2cell(1:numFreq), ...
    'Value', 1, ...
    'Position', [20 475 130 22]);

uilabel(f, 'Position', [20 445 100 22], 'Text', 'High freq (Hz)');
ddHigh = uidropdown(f, ...
    'Items', cellstr(compose('%.0f', highVals)), ...
    'ItemsData', num2cell(1:numFreq), ...
    'Value', numFreq, ...
    'Position', [20 420 130 22]);

uilabel(f, 'Position', [20 390 80 22], 'Text', 'Start idx');
edtStart = uieditfield(f, 'numeric', 'Position', [100 390 80 22], 'Value', 1);

uilabel(f, 'Position', [20 350 80 22], 'Text', 'End idx');
edtEnd = uieditfield(f, 'numeric', 'Position', [100 350 80 22], 'Value', nTime);

uilabel(f, 'Position', [20 310 80 22], 'Text', 'Normalize');
ddNormalize = uidropdown(f, ...
    'Items', {'each', 'global', 'none'}, ...
    'Value', 'each', ...
    'Position', [100 310 100 22]);

uilabel(f, 'Position', [20 270 80 22], 'Text', 'Amp scale');
edtScale = uieditfield(f, 'numeric', 'Position', [100 270 80 22], 'Value', 0.35, 'Limits', [eps Inf]);

uilabel(f, 'Position', [20 230 95 22], 'Text', 'RMS window');
edtWindow = uieditfield(f, 'numeric', ...
    'Position', [100 230 80 22], ...
    'Value', windowSamplesDefault, ...
    'RoundFractionalValues', true, ...
    'Limits', [1 Inf]);

chkSynthetic = uicheckbox(f, ...
    'Text', 'Show synthetic', ...
    'Position', [20 190 120 22], ...
    'Value', true);

uilabel(f, 'Position', [20 170 80 22], 'Text', 'Wavelet');
ddWavelet = uidropdown(f, ...
    'Items', {'Morlet', 'Ricker'}, ...
    'Value', 'Morlet', ...
    'Position', [100 170 80 22]);

uilabel(f, 'Position', [20 150 80 22], 'Text', 'Vp (m/s)');
edtVp = uieditfield(f, 'numeric', 'Position', [100 150 80 22], 'Value', 5000, 'Limits', [eps Inf]);

uilabel(f, 'Position', [20 110 80 22], 'Text', 'f0 (kHz)');
edtF0 = uieditfield(f, 'numeric', ...
    'Position', [100 110 80 22], ...
    'Value', defaultExcitationHz / 1e3, ...
    'Limits', [eps Inf]);

uilabel(f, 'Position', [20 70 80 22], 'Text', 'Syn amp');
edtSynAmp = uieditfield(f, 'numeric', ...
    'Position', [100 70 80 22], ...
    'Value', defaultSourceAmplitude);

lblShapeCycles = uilabel(f, 'Position', [20 30 90 22], 'Text', 'Num cyc');
edtOnsetCycles = uieditfield(f, 'numeric', ...
    'Position', [100 30 80 22], ...
    'Value', 5, ...
    'Limits', [0 Inf]);

btnSort = uibutton(f, ...
    'push', ...
    'Text', 'Sort: distance', ...
    'Position', [20 730 130 28], ...
    'ButtonPushedFcn', @(~, ~) toggleSortMode());

axRaw = uiaxes(f, 'Position', [260 60 560 640]);
title(axRaw, 'Filtered trace map')
xlabel(axRaw, 'Time (\mu s)')
ylabel(axRaw, 'Receiver sorted by distance')

axFilt = uiaxes(f, 'Position', [860 60 560 640]);
title(axFilt, 'Moving RMS intensity map')
xlabel(axFilt, 'Time (\mu s)')
ylabel(axFilt, 'Receiver sorted by distance')

ddSelection.ValueChangedFcn = @(src, ~) updateSelection(src.Value);
ddViewMode.ValueChangedFcn = @(src, ~) updateViewMode(src.Value);
ddLow.ValueChangedFcn = @(~, ~) updatePlot();
ddHigh.ValueChangedFcn = @(~, ~) updatePlot();
edtStart.ValueChangedFcn = @(~, ~) updatePlot();
edtEnd.ValueChangedFcn = @(~, ~) updatePlot();
ddNormalize.ValueChangedFcn = @(~, ~) updatePlot();
edtScale.ValueChangedFcn = @(~, ~) updatePlot();
edtWindow.ValueChangedFcn = @(~, ~) updatePlot();
chkSynthetic.ValueChangedFcn = @(~, ~) updatePlot();
ddWavelet.ValueChangedFcn = @(~, ~) updateWaveletMode();
edtVp.ValueChangedFcn = @(~, ~) updatePlot();
edtF0.ValueChangedFcn = @(~, ~) updatePlot();
edtSynAmp.ValueChangedFcn = @(~, ~) updatePlot();
edtOnsetCycles.ValueChangedFcn = @(~, ~) updatePlot();

refreshSelectionDropdown();
updateWaveletMode();
updateAxisLabels();
updatePlot();

    function updateSequence(value)
        previousSourceLabel = [];
        if ~isempty(sourceLabels) && selectedSourceRow <= numel(sourceLabels)
            previousSourceLabel = sourceLabels(selectedSourceRow);
        end
        previousReceiverLabel = [];
        if ~isempty(receiverLabels) && selectedReceiverRow <= numel(receiverLabels)
            previousReceiverLabel = receiverLabels(selectedReceiverRow);
        end

        selectedSeq = value;
        [activeSourceIndices, activeReceiverIndices, sourceLabels, receiverLabels, sourceIsShear, receiverIsShear] = ...
            getActiveChannelSelection(metadata, selectedSeq, nSrc, nRcv);
        defaultExcitationHz = getDefaultExcitationFrequency(metadata, selectedSeq);
        defaultSourceAmplitude = getDefaultSourceAmplitude(metadata, selectedSeq);
        edtF0.Value = defaultExcitationHz / 1e3;
        edtSynAmp.Value = defaultSourceAmplitude;

        selectedSourceRow = findMatchingRow(sourceLabels, previousSourceLabel);
        selectedReceiverRow = findMatchingRow(receiverLabels, previousReceiverLabel);
        refreshSelectionDropdown();
        updatePlot();
    end

    function refreshSelectionDropdown()
        switch viewMode
            case "source"
                if isempty(sourceLabels)
                    ddSelection.Items = {'No active source'};
                    ddSelection.ItemsData = 1;
                    ddSelection.Value = 1;
                    lblSelection.Text = 'No active source';
                    return;
                end

                selectedSourceRow = min(max(1, selectedSourceRow), numel(sourceLabels));
                ddSelection.Items = arrayfun(@(label, isShear) formatSensorTag('S', label, isShear), ...
                    sourceLabels(:)', sourceIsShear(:)', 'UniformOutput', false);
                ddSelection.ItemsData = num2cell(1:numel(sourceLabels));
                ddSelection.Value = selectedSourceRow;
                lblSelection.Text = sprintf('Selected source: %s', ...
                    formatSensorTag('S', sourceLabels(selectedSourceRow), sourceIsShear(selectedSourceRow)));
            case "receiver"
                if isempty(receiverLabels)
                    ddSelection.Items = {'No active receiver'};
                    ddSelection.ItemsData = 1;
                    ddSelection.Value = 1;
                    lblSelection.Text = 'No active receiver';
                    return;
                end

                selectedReceiverRow = min(max(1, selectedReceiverRow), numel(receiverLabels));
                ddSelection.Items = arrayfun(@(label, isShear) formatSensorTag('R', label, isShear), ...
                    receiverLabels(:)', receiverIsShear(:)', 'UniformOutput', false);
                ddSelection.ItemsData = num2cell(1:numel(receiverLabels));
                ddSelection.Value = selectedReceiverRow;
                lblSelection.Text = sprintf('Selected receiver: %s', ...
                    formatSensorTag('R', receiverLabels(selectedReceiverRow), receiverIsShear(selectedReceiverRow)));
            otherwise
                error('visualizeTrace:UnknownViewMode', ...
                    'Unknown view mode "%s".', viewMode)
        end
    end

    function toggleSortMode()
        if sortMode == "distance"
            sortMode = "number";
        else
            sortMode = "distance";
        end
        btnSort.Text = sprintf('Sort: %s', sortMode);
        updateAxisLabels();
        updatePlot();
    end

    function updateAxisLabels()
        if sortMode == "distance"
            suffix = 'sorted by distance';
        else
            suffix = 'sorted by number';
        end

        switch viewMode
            case "source"
                yText = sprintf('Receiver %s', suffix);
            case "receiver"
                yText = sprintf('Source %s', suffix);
            otherwise
                error('visualizeTrace:UnknownViewMode', ...
                    'Unknown view mode "%s".', viewMode)
        end
        ylabel(axRaw, yText)
        ylabel(axFilt, yText)
    end

    function updateSelection(value)
        switch viewMode
            case "source"
                selectedSourceRow = value;
            case "receiver"
                selectedReceiverRow = value;
            otherwise
                error('visualizeTrace:UnknownViewMode', ...
                    'Unknown view mode "%s".', viewMode)
        end
        updatePlot();
    end

    function updateViewMode(value)
        viewMode = string(value);
        refreshSelectionDropdown();
        updateAxisLabels();
        updatePlot();
    end

    function updateWaveletMode()
        switch lower(string(ddWavelet.Value))
            case "morlet"
                lblShapeCycles.Text = 'Num cyc';
                if edtOnsetCycles.Value < 1
                    edtOnsetCycles.Value = 5;
                end
            case "ricker"
                lblShapeCycles.Text = 'Onset cyc';
                if edtOnsetCycles.Value > 3
                    edtOnsetCycles.Value = 1.5;
                end
        end
        updatePlot();
    end

    function updatePlot()
        if isempty(activeSourceIndices) || isempty(activeReceiverIndices)
            cla(axRaw);
            cla(axFilt);
            title(axRaw, 'No active source/receiver channels found in metadata');
            title(axFilt, 'No active source/receiver channels found in metadata');
            lblSelection.Text = 'No active source/receiver';
            return;
        end

        lowIdx = round(ddLow.Value);
        highIdx = round(ddHigh.Value);
        t1 = max(1, round(edtStart.Value));
        t2 = min(nTime, round(edtEnd.Value));
        amplitudeScale = edtScale.Value;
        windowSamples = round(edtWindow.Value);
        showSynthetic = logical(chkSynthetic.Value);
        waveletType = lower(string(ddWavelet.Value));
        Vp_mps = edtVp.Value;
        f0_Hz = edtF0.Value * 1e3;
        syntheticAmplitude = edtSynAmp.Value;
        shapeCycles = edtOnsetCycles.Value;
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

        if ~(isfinite(Vp_mps) && Vp_mps > 0)
            cla(axRaw);
            cla(axFilt);
            title(axRaw, 'Vp must be positive');
            title(axFilt, 'Vp must be positive');
            return;
        end

        if ~(isfinite(f0_Hz) && f0_Hz > 0)
            cla(axRaw);
            cla(axFilt);
            title(axRaw, 'Synthetic f0 must be positive');
            title(axFilt, 'Synthetic f0 must be positive');
            return;
        end

        if ~(isfinite(shapeCycles) && shapeCycles >= 0)
            cla(axRaw);
            cla(axFilt);
            title(axRaw, 'Shape cycles must be non-negative');
            title(axFilt, 'Shape cycles must be non-negative');
            return;
        end

        meta = getSequenceMetadata(metadata, selectedSeq);
        timeMask = false(size(timeUsAll));
        timeMask(t1:t2) = true;

        dataFiltGrid = getFilteredGridForSequence(selectedSeq);
        switch viewMode
            case "source"
                selectedSourceRow = min(max(1, round(ddSelection.Value)), numel(activeSourceIndices));
                ddSelection.Value = selectedSourceRow;
                lblSelection.Text = sprintf('Selected source: %s', ...
                    formatSensorTag('S', sourceLabels(selectedSourceRow), sourceIsShear(selectedSourceRow)));

                [counterpartDataIndicesSorted, counterpartDistances, counterpartPlattenClass, counterpartDisplayLabels] = ...
                    getOrderedReceivers(meta, selectedSourceRow, activeReceiverIndices, receiverLabels, receiverIsShear, sortMode);

                anchorDataIndex = activeSourceIndices(selectedSourceRow);
                anchorTag = formatSensorTag('S', sourceLabels(selectedSourceRow), sourceIsShear(selectedSourceRow));
                filtTraces = squeeze(dataFiltGrid{lowIdx, highIdx}(1, :, anchorDataIndex, counterpartDataIndicesSorted))';
            case "receiver"
                selectedReceiverRow = min(max(1, round(ddSelection.Value)), numel(activeReceiverIndices));
                ddSelection.Value = selectedReceiverRow;
                lblSelection.Text = sprintf('Selected receiver: %s', ...
                    formatSensorTag('R', receiverLabels(selectedReceiverRow), receiverIsShear(selectedReceiverRow)));

                [counterpartDataIndicesSorted, counterpartDistances, counterpartPlattenClass, counterpartDisplayLabels] = ...
                    getOrderedSources(meta, selectedReceiverRow, activeSourceIndices, sourceLabels, sourceIsShear, sortMode);

                anchorDataIndex = activeReceiverIndices(selectedReceiverRow);
                anchorTag = formatSensorTag('R', receiverLabels(selectedReceiverRow), receiverIsShear(selectedReceiverRow));
                filtTraces = squeeze(dataFiltGrid{lowIdx, highIdx}(1, :, counterpartDataIndicesSorted, anchorDataIndex))';
            otherwise
                error('visualizeTrace:UnknownViewMode', ...
                    'Unknown view mode "%s".', viewMode)
        end

        filtTraces = ensureTraceMatrix(filtTraces, numel(counterpartDataIndicesSorted));
        syntheticTraces = [];
        if showSynthetic
            syntheticTraces = buildSyntheticTraces(timeUsAll / 1e6, counterpartDistances, Vp_mps, f0_Hz, syntheticAmplitude, shapeCycles, waveletType);
        end

        plotDistanceMap(axRaw, filtTraces, timeUsAll, timeMask, counterpartDisplayLabels, counterpartDistances, ...
            normalizeMode, amplitudeScale, ...
            sprintf('Filtered | Seq %d | %s | %.0f - %.0f Hz', ...
                selectedSeq, anchorTag, lowVals(lowIdx), highVals(highIdx)), ...
            syntheticTraces, counterpartPlattenClass);

        energyTraces = movingRmsTraces(filtTraces, windowSamples);
        syntheticEnergyTraces = [];
        if showSynthetic
            syntheticEnergyTraces = movingRmsTraces(syntheticTraces, windowSamples);
        end

        plotDistanceMap(axFilt, energyTraces, timeUsAll, timeMask, counterpartDisplayLabels, counterpartDistances, ...
            normalizeMode, amplitudeScale, ...
            sprintf('Moving RMS | Seq %d | %s | Sort %s | Window %d samples', ...
                selectedSeq, anchorTag, sortMode, windowSamples), ...
            syntheticEnergyTraces, counterpartPlattenClass);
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

function syntheticTraces = buildSyntheticTraces(time_s, receiverDistances_m, Vp_mps, f0_Hz, amplitude, shapeCycles, waveletType)
nReceivers = numel(receiverDistances_m);
syntheticTraces = zeros(nReceivers, numel(time_s));

for iReceiver = 1:nReceivers
    switch waveletType
        case "morlet"
            syntheticTraces(iReceiver, :) = syntheticMorletArrival( ...
                time_s, receiverDistances_m(iReceiver), Vp_mps, f0_Hz, ...
                "LaunchTime_s", 0, ...
                "Amplitude", amplitude, ...
                "Polarity", "positive", ...
                "NumCycles", max(shapeCycles, eps), ...
                "ArrivalReference", "onset");
        case "ricker"
            syntheticTraces(iReceiver, :) = syntheticRickerArrival( ...
                time_s, receiverDistances_m(iReceiver), Vp_mps, f0_Hz, ...
                "LaunchTime_s", 0, ...
                "Amplitude", amplitude, ...
                "Polarity", "positive", ...
                "OnsetCycles", shapeCycles, ...
                "ArrivalReference", "onset");
        otherwise
            error('visualizeTrace:UnknownWaveletType', ...
                'Unknown wavelet type "%s".', waveletType)
    end
end
end

function plotDistanceMap(ax, traces, timeUs, timeMask, receiverDisplayLabels, receiverDistances, normalizeMode, amplitudeScale, plotTitle, varargin)
timeUs = timeUs(timeMask);
traces = traces(:, timeMask);
tracesScaled = scaleTraces(traces, normalizeMode, amplitudeScale);
syntheticScaled = [];
receiverPlattenClass = repmat("opposite", size(tracesScaled, 1), 1);

if ~isempty(varargin) && ~isempty(varargin{1})
    syntheticTraces = varargin{1};
    syntheticTraces = syntheticTraces(:, timeMask);
    syntheticScaled = scaleTraces(syntheticTraces, normalizeMode, amplitudeScale);
end

if numel(varargin) >= 2 && ~isempty(varargin{2})
    receiverPlattenClass = string(varargin{2}(:));
end

cla(ax);
hold(ax, 'on')

yBase = 1:size(tracesScaled, 1);
for iTrace = 1:size(tracesScaled, 1)
    lineWidth = 1.5;
    [traceColor, traceLineStyle, syntheticColor, syntheticLineStyle] = getPlattenStyle(receiverPlattenClass(iTrace));

    plot(ax, timeUs, yBase(iTrace) + tracesScaled(iTrace, :), ...
        'Color', traceColor, 'LineStyle', traceLineStyle, 'LineWidth', lineWidth)
    if ~isempty(syntheticScaled)
        plot(ax, timeUs, yBase(iTrace) + syntheticScaled(iTrace, :), ...
            'Color', syntheticColor, 'LineStyle', syntheticLineStyle, 'LineWidth', lineWidth)
    end
end

hold(ax, 'off')
set(ax, 'YDir', 'normal')
set(ax, 'YTick', yBase)
set(ax, 'YTickLabel', compose('%s | %.4g mm', string(receiverDisplayLabels(:)), 1e3 * receiverDistances(:)))
xlabel(ax, 'Time (\mu s)')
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

function [receiverIndicesSorted, receiverDistancesSorted, receiverPlattenClassSorted, receiverDisplayLabelsSorted] = getOrderedReceivers(meta, sourceRow, receiverDataIndices, receiverLabels, receiverIsShear, sortMode)
receiverRows = 1:numel(receiverDataIndices);
receiverDistances = computeReceiverDistances(meta.myTransducers, meta.myPlattens, sourceRow, receiverRows);
receiverDisplayLabels = arrayfun(@(label, isShear) formatSensorTag('R', label, isShear), ...
    receiverLabels(:)', receiverIsShear(:)', 'UniformOutput', false);

switch lower(string(sortMode))
    case "distance"
        [receiverDistancesSorted, sortOrder] = sort(receiverDistances, 'ascend');
    case "number"
        [~, sortOrder] = sort(receiverLabels, 'ascend');
        receiverDistancesSorted = receiverDistances(sortOrder);
    otherwise
        error('visualizeTrace:UnknownSortMode', ...
            'Unknown sort mode "%s".', sortMode)
end

receiverIndicesSorted = receiverDataIndices(sortOrder);
receiverPlattenClass = classifyReceiverPlattens(meta.myTransducers, meta.myPlattens, sourceRow, receiverRows);
receiverPlattenClassSorted = receiverPlattenClass(sortOrder);
receiverDisplayLabelsSorted = receiverDisplayLabels(sortOrder);
end

function [sourceIndicesSorted, sourceDistancesSorted, sourcePlattenClassSorted, sourceDisplayLabelsSorted] = getOrderedSources(meta, receiverRow, sourceDataIndices, sourceLabels, sourceIsShear, sortMode)
sourceRows = 1:numel(sourceDataIndices);
sourceDistances = computeSourceDistances(meta.myTransducers, meta.myPlattens, receiverRow, sourceRows);
sourceDisplayLabels = arrayfun(@(label, isShear) formatSensorTag('S', label, isShear), ...
    sourceLabels(:)', sourceIsShear(:)', 'UniformOutput', false);

switch lower(string(sortMode))
    case "distance"
        [sourceDistancesSorted, sortOrder] = sort(sourceDistances, 'ascend');
    case "number"
        [~, sortOrder] = sort(sourceLabels, 'ascend');
        sourceDistancesSorted = sourceDistances(sortOrder);
    otherwise
        error('visualizeTrace:UnknownSortMode', ...
            'Unknown sort mode "%s".', sortMode)
end

sourceIndicesSorted = sourceDataIndices(sortOrder);
sourcePlattenClass = classifySourcePlattens(meta.myTransducers, meta.myPlattens, receiverRow, sourceRows);
sourcePlattenClassSorted = sourcePlattenClass(sortOrder);
sourceDisplayLabelsSorted = sourceDisplayLabels(sortOrder);
end

function tag = formatSensorTag(prefix, label, isShear)
tag = sprintf('%s%d', prefix, label);
if isShear
    tag = sprintf('%s (s)', tag);
end
end

function receiverPlattenClass = classifyReceiverPlattens(transducers, plattens, sourceRow, receiverRows)
sourcePlatten = transducers.platten(sourceRow);
receiverObjectIndices = transducers.n_sources + receiverRows(:);
receiverPlattens = transducers.platten(receiverObjectIndices);
sourceFace = getPlattenFace(plattens, sourcePlatten);

receiverPlattenClass = strings(numel(receiverRows), 1);
for iReceiver = 1:numel(receiverRows)
    receiverPlatten = receiverPlattens(iReceiver);
    if receiverPlatten == sourcePlatten
        receiverPlattenClass(iReceiver) = "same";
        continue;
    end

    receiverFace = getPlattenFace(plattens, receiverPlatten);
    if isOppositeFace(sourceFace, receiverFace)
        receiverPlattenClass(iReceiver) = "opposite";
    else
        receiverPlattenClass(iReceiver) = "adjacent";
    end
end
end

function sourcePlattenClass = classifySourcePlattens(transducers, plattens, receiverRow, sourceRows)
receiverObjectIndex = transducers.n_sources + receiverRow;
receiverPlatten = transducers.platten(receiverObjectIndex);
sourcePlattens = transducers.platten(sourceRows(:));
receiverFace = getPlattenFace(plattens, receiverPlatten);

sourcePlattenClass = strings(numel(sourceRows), 1);
for iSource = 1:numel(sourceRows)
    sourcePlatten = sourcePlattens(iSource);
    if sourcePlatten == receiverPlatten
        sourcePlattenClass(iSource) = "same";
        continue;
    end

    sourceFace = getPlattenFace(plattens, sourcePlatten);
    if isOppositeFace(receiverFace, sourceFace)
        sourcePlattenClass(iSource) = "opposite";
    else
        sourcePlattenClass(iSource) = "adjacent";
    end
end
end

function face = getPlattenFace(plattens, plattenId)
for iPlatten = 1:numel(plattens)
    if string(plattens(iPlatten).id) == string(plattenId)
        face = string(plattens(iPlatten).face);
        return;
    end
end

error('visualizeTrace:MissingPlattenFace', ...
    'Could not find face information for platten %s.', string(plattenId))
end

function tf = isOppositeFace(faceA, faceB)
faceA = upper(string(faceA));
faceB = upper(string(faceB));

tf = (faceA == "E" && faceB == "W") || ...
     (faceA == "W" && faceB == "E") || ...
     (faceA == "N" && faceB == "S") || ...
     (faceA == "S" && faceB == "N") || ...
     (faceA == "T" && faceB == "B") || ...
     (faceA == "B" && faceB == "T");
end

function [traceColor, traceLineStyle, syntheticColor, syntheticLineStyle] = getPlattenStyle(receiverPlattenClass)
switch lower(string(receiverPlattenClass))
    case "same"
        traceColor = [0.55 0.55 0.55];
        traceLineStyle = '--';
        syntheticColor = [0.90 0.65 0.65];
        syntheticLineStyle = '--';
    case "opposite"
        traceColor = [0 0 0];
        traceLineStyle = '-';
        syntheticColor = [0.95 0.45 0.45];
        syntheticLineStyle = '-';
    case "adjacent"
        traceColor = [0.55 0.55 0.55];
        traceLineStyle = '-';
        syntheticColor = [0.90 0.65 0.65];
        syntheticLineStyle = '-';
    otherwise
        error('visualizeTrace:UnknownPlattenClass', ...
            'Unknown receiver platten class "%s".', string(receiverPlattenClass))
end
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

function sourceDistances = computeSourceDistances(transducers, plattens, receiverRow, sourceRows)
xyzTransd = calc_global_coord(transducers, plattens);

receiverObjectIndex = transducers.n_sources + receiverRow;
sourceObjectIndices = sourceRows(:);

if receiverObjectIndex < 1 || receiverObjectIndex > size(xyzTransd, 1)
    error('visualizeTrace:ReceiverGeometryIndexOutOfRange', ...
        'Computed receiver geometry index %d is out of range.', receiverObjectIndex)
end

if any(sourceObjectIndices < 1) || any(sourceObjectIndices > size(xyzTransd, 1))
    error('visualizeTrace:SourceGeometryIndexOutOfRange', ...
        ['Computed source geometry indices are out of range.\n' ...
         'Source rows in active list: %s\n' ...
         'Computed source geometry indices: %s'], ...
        mat2str(sourceRows(:)'), mat2str(sourceObjectIndices(:)'))
end

receiverXYZ = xyzTransd(receiverObjectIndex, :);
sourceXYZ = xyzTransd(sourceObjectIndices, :);
deltaXYZ = sourceXYZ - receiverXYZ;
sourceDistances = sqrt(sum(deltaXYZ.^2, 2));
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

function value = getNestedNumericValue(s, candidatePaths)
value = nan;

for iPath = 1:numel(candidatePaths)
    tokens = split(candidatePaths{iPath}, ".");
    current = s;
    success = true;

    for iToken = 1:numel(tokens)
        if ~isstruct(current)
            success = false;
            break;
        end

        fieldNames = fieldnames(current);
        validNames = matlab.lang.makeValidName(fieldNames);
        target = matlab.lang.makeValidName(tokens{iToken});
        hit = find(strcmp(validNames, target), 1, 'first');

        if isempty(hit)
            success = false;
            break;
        end

        current = current.(fieldNames{hit});
    end

    if ~success
        continue;
    end

    if ischar(current) || isstring(current)
        current = str2double(string(current));
    end

    if isnumeric(current) && isscalar(current) && isfinite(current)
        value = double(current);
        return;
    end
end
end

function value = searchStructForNumericField(s, requiredTerms)
value = nan;

if ~isstruct(s)
    return;
end

fieldNames = fieldnames(s);
for iField = 1:numel(fieldNames)
    fieldName = string(fieldNames{iField});
    fieldValue = s.(fieldNames{iField});

    if isstruct(fieldValue)
        value = searchStructForNumericField(fieldValue, requiredTerms);
        if ~isnan(value)
            return;
        end
        continue;
    end

    normalizedField = lower(regexprep(fieldName, '[^a-z0-9]+', ' '));
    hasAllTerms = all(contains(normalizedField, lower(requiredTerms)));

    if hasAllTerms
        if ischar(fieldValue) || isstring(fieldValue)
            fieldValue = str2double(string(fieldValue));
        end

        if isnumeric(fieldValue) && isscalar(fieldValue) && isfinite(fieldValue)
            value = double(fieldValue);
            return;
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
        return;
    end

    nextDir = string(fileparts(currentDir));
    if nextDir == currentDir
        error("Could not find a parent directory containing: %s", strjoin(requiredFolderNames, ", "));
    end

    currentDir = nextDir;
end
end
