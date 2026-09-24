%% viewVelocitySignals.m
% -------------------------------------------------------------------------
% GEL - EPFL - 2026
%
% Inspect the S0-R0 waveform for the acquisitions listed in an Excel file.
% Each Excel row is one acquisition and its File value is matched to the
% numeric identifier in a JSON/BIN filename in Data/Raw.  One sequence per
% file is expected.
%
% Required Excel columns: File, Frequency, Block, Axis, Distance
% The File column may be numeric (for example 181440) or text.
% -------------------------------------------------------------------------

%% Initialization
close all
clearvars
clc

scriptPath = matlab.desktop.editor.getActiveFilename;
scriptFolder = fileparts(scriptPath);
repoRoot = findParentWithFolders(scriptFolder, "src");
experimentDirectory = findParentWithFolders(scriptFolder, ["Data","Figures","Setup","Scripts"]);

addpath(genpath(fullfile(repoRoot, "src")), '-begin')

rawDataDirectory = fullfile(experimentDirectory, "Data", "Raw");
processedDataDirectory = fullfile(experimentDirectory, "Data", "Processed");
setupDirectory = fullfile(experimentDirectory, "Setup");

%% [USER INPUT] - signal viewer options

% Name of the Excel acquisition table in Setup.  Set this to "" to select
% the file interactively when the script starts.
sequenceInfoFilename = "sequences_infos.xlsx";

% Fixed bandpass cutoffs used for every selected signal [Hz].
lowCutoff_Hz = 1e5;
highCutoff_Hz = 3e6;

% Butterworth filter order.
filterOrder = 4;

% Moving-RMS window used to display the filtered-signal energy [samples].
% energy = sqrt(movmean(signal.^2, window)).
energyWindowSamples = 40;

% First sample used to calculate raw-signal extrema. Earlier samples are
% excluded as acquisition noise. Extrema are recalculated at every launch.
noiseIndex = 500;

%% Read and validate the acquisition table

sequenceInfoPath = selectSequenceInfoFile(setupDirectory, sequenceInfoFilename);
sequenceInfo = readtable(sequenceInfoPath, "PreserveVariableNames", true);
requiredColumns = ["File", "Frequency", "Block", "Axis", "Distance"];
missingColumns = requiredColumns(~ismember(requiredColumns, string(sequenceInfo.Properties.VariableNames)));
if ~isempty(missingColumns)
    error("viewVelocitySignals:MissingColumns", ...
        "The Excel file is missing required column(s): %s", strjoin(missingColumns, ", "))
end
if height(sequenceInfo) == 0
    error("viewVelocitySignals:EmptyTable", "The Excel file contains no acquisition rows.")
end

%% Match Excel rows to raw files and launch the viewer

rawFiles = buildRawFileManifest(rawDataDirectory);
[filePaths, rawFileStatus] = matchRowsToRawFiles(sequenceInfo.File, rawFiles);
sequenceInfo.RawFileStatus = rawFileStatus;
sequenceInfo = loadLatestArrivalTimesIfRequested(sequenceInfo, processedDataDirectory);
sequenceInfo = addSignalExtrema(sequenceInfo, filePaths, noiseIndex);
launchVelocitySignalViewer(sequenceInfo, filePaths, lowCutoff_Hz, highCutoff_Hz, filterOrder, energyWindowSamples, noiseIndex, processedDataDirectory)

%% Local functions

function sequenceInfoPath = selectSequenceInfoFile(setupDirectory, filename)
filename = string(filename);
if strlength(filename) > 0
    sequenceInfoPath = fullfile(setupDirectory, filename);
    if ~isfile(sequenceInfoPath)
        error("viewVelocitySignals:MissingExcelFile", ...
            "Excel acquisition table not found: %s", sequenceInfoPath)
    end
    return
end

[selectedFile, selectedFolder] = uigetfile( ...
    {"*.xlsx;*.xls", "Excel files (*.xlsx, *.xls)"}, ...
    "Select sequences_infos acquisition table", setupDirectory);
if isequal(selectedFile, 0)
    error("viewVelocitySignals:NoExcelFileSelected", "No Excel acquisition table was selected.")
end
sequenceInfoPath = fullfile(selectedFolder, selectedFile);
end

function rawFiles = buildRawFileManifest(rawDataDirectory)
jsonFiles = dir(fullfile(rawDataDirectory, "*.json"));
if isempty(jsonFiles)
    error("viewVelocitySignals:NoRawFiles", "No JSON files found in %s.", rawDataDirectory)
end

jsonFiles = jsonFiles(~startsWith({jsonFiles.name}, "."));
stems = strings(numel(jsonFiles), 1);
binPaths = strings(numel(jsonFiles), 1);
jsonPaths = strings(numel(jsonFiles), 1);

for iFile = 1:numel(jsonFiles)
    [~, stems(iFile)] = fileparts(jsonFiles(iFile).name);
    jsonPaths(iFile) = fullfile(jsonFiles(iFile).folder, jsonFiles(iFile).name);
    binPaths(iFile) = fullfile(jsonFiles(iFile).folder, stems(iFile) + ".bin");
end

hasBin = isfile(binPaths);
if any(~hasBin)
    warning("viewVelocitySignals:MissingBinFiles", ...
        "Ignoring %d JSON file(s) without a matching BIN file.", sum(~hasBin))
end

rawFiles = table(stems(hasBin), jsonPaths(hasBin), binPaths(hasBin), ...
    'VariableNames', ["Stem", "JsonPath", "BinPath"]);
end

function [filePaths, status] = matchRowsToRawFiles(fileColumn, rawFiles)
fileIds = string(fileColumn);
filePaths = strings(numel(fileIds), 1);
status = repmat("Available", numel(fileIds), 1);

for iRow = 1:numel(fileIds)
    id = strtrim(fileIds(iRow));
    if ismissing(id) || strlength(id) == 0
        status(iRow) = "Missing File value";
        continue
    end

    % The digit boundaries avoid matching e.g. File 18144 to a stem with 181440.
    matches = ~cellfun('isempty', regexp(cellstr(rawFiles.Stem), ...
        ['(?<!\\d)' regexptranslate('escape', char(id)) '(?!\\d)'], 'once'));
    nMatches = sum(matches);
    if nMatches == 0
        status(iRow) = "Raw file not found";
    elseif nMatches > 1
        status(iRow) = "Multiple raw-file matches";
    else
        filePaths(iRow) = rawFiles.BinPath(matches);
    end
end

unavailable = status ~= "Available";
if any(unavailable)
    warning("viewVelocitySignals:UnavailableRawFiles", ...
        "%d Excel row(s) have no unique JSON/BIN match in Data/Raw. They are marked in the RawFileStatus column.", ...
        sum(unavailable))
end
end

function sequenceInfo = loadLatestArrivalTimesIfRequested(sequenceInfo, processedDataDirectory)
[latestPath, latestNumber] = findLatestPickedTimeFile(processedDataDirectory);
if strlength(latestPath) == 0
    return
end

choice = questdlg(sprintf("Found picked_time_%02d. Load its picked arrival times?", latestNumber), ...
    "Existing arrival picks", "Load", "Start fresh", "Load");
if ~strcmp(choice, "Load")
    return
end

loaded = load(latestPath, "pickedTimeTable");
if ~isfield(loaded, "pickedTimeTable") || ~istable(loaded.pickedTimeTable)
    error("viewVelocitySignals:InvalidPickedTimeFile", ...
        "%s does not contain a valid pickedTimeTable.", latestPath)
end

savedTable = loaded.pickedTimeTable;
requiredColumns = ["File", "ArrivalTime_us"];
if ~all(ismember(requiredColumns, string(savedTable.Properties.VariableNames)))
    error("viewVelocitySignals:InvalidPickedTimeFile", ...
        "%s must contain File and ArrivalTime_us columns.", latestPath)
end

[isMatched, savedRow] = ismember(string(sequenceInfo.File), string(savedTable.File));
sequenceInfo.ArrivalTime_us = nan(height(sequenceInfo), 1);
sequenceInfo.ArrivalTime_us(isMatched) = savedTable.ArrivalTime_us(savedRow(isMatched));
fprintf("Loaded arrival picks from picked_time_%02d (%d matching acquisition rows).\n", ...
    latestNumber, sum(isMatched))
end

function [latestPath, latestNumber] = findLatestPickedTimeFile(processedDataDirectory)
latestPath = "";
latestNumber = -1;
if ~isfolder(processedDataDirectory)
    return
end

files = dir(fullfile(processedDataDirectory, "picked_time_*.mat"));
for iFile = 1:numel(files)
    token = regexp(files(iFile).name, '^picked_time_(\d+)\.mat$', 'tokens', 'once');
    if isempty(token)
        continue
    end
    fileNumber = str2double(token{1});
    if fileNumber > latestNumber
        latestNumber = fileNumber;
        latestPath = fullfile(files(iFile).folder, files(iFile).name);
    end
end
end

function sequenceInfo = addSignalExtrema(sequenceInfo, filePaths, noiseIndex)
if ~isscalar(noiseIndex) || noiseIndex < 1 || mod(noiseIndex, 1) ~= 0
    error("viewVelocitySignals:InvalidNoiseIndex", "noiseIndex must be a positive integer.")
end

sequenceInfo.SignalMin = nan(height(sequenceInfo), 1);
sequenceInfo.SignalMax = nan(height(sequenceInfo), 1);
for iRow = 1:height(sequenceInfo)
    if strlength(filePaths(iRow)) == 0
        continue
    end

    try
        % Suppress load_data's progress output while processing every row.
        evalc('trace = load_data(char(filePaths(iRow)), 1, 1, 1);');
        trace = squeeze(trace);
        if numel(trace) < noiseIndex
            warning("viewVelocitySignals:NoiseIndexPastTrace", ...
                "File %s has only %d samples; SignalMin and SignalMax remain NaN.", ...
                string(sequenceInfo.File(iRow)), numel(trace))
            continue
        end
        trace = trace(noiseIndex:end);
        sequenceInfo.SignalMin(iRow) = min(trace);
        sequenceInfo.SignalMax(iRow) = max(trace);
    catch exception
        warning("viewVelocitySignals:SignalExtremaUnavailable", ...
            "Could not calculate extrema for File %s: %s", ...
            string(sequenceInfo.File(iRow)), exception.message)
    end
end
end

function launchVelocitySignalViewer(sequenceInfo, filePaths, lowCutoff_Hz, highCutoff_Hz, filterOrder, energyWindowSamples, noiseIndex, processedDataDirectory)
if ~isscalar(lowCutoff_Hz) || ~isscalar(highCutoff_Hz) || lowCutoff_Hz <= 0 || highCutoff_Hz <= lowCutoff_Hz
    error("viewVelocitySignals:InvalidCutoffs", "Specify positive cutoffs with lowCutoff_Hz < highCutoff_Hz.")
end
if ~isscalar(energyWindowSamples) || energyWindowSamples < 1 || mod(energyWindowSamples, 1) ~= 0
    error("viewVelocitySignals:InvalidEnergyWindow", "energyWindowSamples must be a positive integer.")
end
if ~ismember("ArrivalTime_us", string(sequenceInfo.Properties.VariableNames))
    sequenceInfo.ArrivalTime_us = nan(height(sequenceInfo), 1);
end

selectedRow = 1;
cachedRow = NaN;
cachedRaw = [];
cachedFiltered = [];
cachedEnergy = [];
cachedFs = NaN;
isPicking = false;
isDraggingPick = false;
pickSignalLine = gobjects(0);
pickEnergyLine = gobjects(0);

f = uifigure("Name", "Velocity signal viewer (S0-R0)", "Position", [100 100 1280 680]);
uilabel(f, "Position", [20 640 300 22], ...
    "Text", sprintf("S0-R0 | fixed bandpass: %.0f - %.0f Hz", lowCutoff_Hz, highCutoff_Hz));
uibutton(f, "push", "Text", "Save picks", ...
    "Position", [330 638 100 26], "ButtonPushedFcn", @(~, ~) savePickedTimes());

tableWidth = 410;
infoTable = uitable(f, "Data", sequenceInfo, "Position", [20 30 tableWidth 600], ...
    "ColumnEditable", false, "CellSelectionCallback", @selectRow);

uilabel(f, "Position", [465 640 80 22], "Text", "Start idx");
startField = uieditfield(f, "numeric", "Position", [540 640 85 22], "Value", 1);
uilabel(f, "Position", [650 640 75 22], "Text", "End idx");
endField = uieditfield(f, "numeric", "Position", [715 640 85 22], "Value", 1);
pickButton = uibutton(f, "push", "Text", "Pick arrival", ...
    "Position", [825 638 110 26], "ButtonPushedFcn", @(~, ~) enablePicking());
pickInstruction = uilabel(f, "Position", [950 640 285 22], ...
    "Text", "Select a row, then click Pick arrival.");

axSignal = uiaxes(f, "Position", [465 355 780 255]);
ylabel(axSignal, "Amplitude")
title(axSignal, "Loading selected acquisition...")

axEnergy = uiaxes(f, "Position", [465 55 780 230]);
xlabel(axEnergy, "Sample index")
ylabel(axEnergy, "Moving RMS amplitude")
title(axEnergy, sprintf("Filtered-signal energy (moving RMS, %d samples)", energyWindowSamples))

% Keep the energy view synchronized with waveform zooming and panning.
% The waveform axis is intentionally the master to avoid circular callbacks.
xLimitListener = addlistener(axSignal, "XLim", "PostSet", ...
    @(src, event) synchronizeEnergyXLimits(event.AffectedObject.XLim));

startField.ValueChangedFcn = @(~, ~) updatePlot();
endField.ValueChangedFcn = @(~, ~) updatePlot();
updatePlot()

    function selectRow(~, event)
        if isempty(event.Indices)
            return
        end
        disablePicking();
        selectedRow = event.Indices(1);
        updatePlot()
    end

    function updatePlot()
        disablePicking();
        try
            loadSelectedSignal();
        catch exception
            cla(axSignal)
            cla(axEnergy)
            title(axSignal, "Could not load selected acquisition")
            title(axEnergy, "")
            uialert(f, exception.message, "Signal loading error")
            return
        end

        nSamples = numel(cachedRaw);
        if endField.Value == 1 || endField.Value > nSamples
            endField.Value = nSamples;
        end
        startIndex = max(1, round(startField.Value));
        endIndex = min(nSamples, round(endField.Value));
        if startIndex >= endIndex
            cla(axSignal)
            cla(axEnergy)
            title(axSignal, "Invalid time window")
            title(axEnergy, "")
            return
        end

        plot(axSignal, startIndex:endIndex, cachedRaw(startIndex:endIndex), "Color", [0.75 0.75 0.75]); hold(axSignal, "on")
        plot(axSignal, startIndex:endIndex, cachedFiltered(startIndex:endIndex), "k", "LineWidth", 1); hold(axSignal, "off")
        legend(axSignal, {"Raw", "Filtered"}, "Location", "best")
        title(axSignal, makeTitle(sequenceInfo(selectedRow, :), cachedFs, lowCutoff_Hz, highCutoff_Hz))

        plot(axEnergy, startIndex:endIndex, cachedEnergy(startIndex:endIndex), "Color", [0.1 0.35 0.8], "LineWidth", 1)
        title(axEnergy, sprintf("Filtered-signal energy (moving RMS, %d samples)", energyWindowSamples))
        xlim(axSignal, [startIndex endIndex])
        drawnow
    end

    function enablePicking()
        if isempty(cachedRaw)
            return
        end

        disablePicking();
        isPicking = true;
        pickButton.Text = "Picking active";
        pickInstruction.Text = "Drag the red line to the wave arrival.";

        existingTime_us = sequenceInfo.ArrivalTime_us(selectedRow);
        if isfinite(existingTime_us)
            pickSample = existingTime_us * 1e-6 * cachedFs + 1;
        else
            pickSample = mean(axSignal.XLim);
        end
        pickSample = min(max(pickSample, axSignal.XLim(1)), axSignal.XLim(2));
        createPickLines(pickSample);
    end

    function createPickLines(pickSample)
        pickSignalLine = xline(axSignal, pickSample, "r-", "LineWidth", 1.5, ...
            "ButtonDownFcn", @(src, ~) startPickDrag(src, axSignal));
        pickEnergyLine = xline(axEnergy, pickSample, "r-", "LineWidth", 1.5, ...
            "ButtonDownFcn", @(src, ~) startPickDrag(src, axEnergy));
    end

    function startPickDrag(~, dragAxis)
        if ~isPicking
            return
        end
        isDraggingPick = true;
        f.WindowButtonMotionFcn = @(~, ~) dragPickLine(dragAxis);
        f.WindowButtonUpFcn = @(~, ~) stopPickDrag();
    end

    function dragPickLine(dragAxis)
        if ~isDraggingPick || ~isvalid(dragAxis)
            return
        end
        pickSample = dragAxis.CurrentPoint(1, 1);
        pickSample = min(max(pickSample, axSignal.XLim(1)), axSignal.XLim(2));
        pickSignalLine.Value = pickSample;
        pickEnergyLine.Value = pickSample;
    end

    function stopPickDrag()
        if ~isDraggingPick
            return
        end
        isDraggingPick = false;
        f.WindowButtonMotionFcn = [];
        f.WindowButtonUpFcn = [];
        saveArrivalPick(pickSignalLine.Value);
    end

    function saveArrivalPick(pickSample)
        pickSample = round(pickSample);
        pickSignalLine.Value = pickSample;
        pickEnergyLine.Value = pickSample;
        sequenceInfo.ArrivalTime_us(selectedRow) = (pickSample - 1) / cachedFs * 1e6;
        infoTable.Data = sequenceInfo;
        pickInstruction.Text = sprintf("Arrival: %.3f us (sample %d).", ...
            sequenceInfo.ArrivalTime_us(selectedRow), pickSample);
    end

    function savePickedTimes()
        if ~isfolder(processedDataDirectory)
            mkdir(processedDataDirectory);
        end
        [~, latestNumber] = findLatestPickedTimeFile(processedDataDirectory);
        outputNumber = latestNumber + 1;
        outputPath = fullfile(processedDataDirectory, sprintf("picked_time_%02d.mat", outputNumber));

        pickedTimeTable = sequenceInfo;
        saveInfo = struct( ...
            "CreatedAt", datetime("now"), ...
            "LowCutoff_Hz", lowCutoff_Hz, ...
            "HighCutoff_Hz", highCutoff_Hz, ...
            "FilterOrder", filterOrder, ...
            "EnergyWindowSamples", energyWindowSamples, ...
            "NoiseIndex", noiseIndex);
        save(outputPath, "pickedTimeTable", "saveInfo")

        pickInstruction.Text = sprintf("Saved %s.", string(extractAfter(outputPath, processedDataDirectory)));
    end

    function disablePicking()
        isPicking = false;
        isDraggingPick = false;
        f.WindowButtonMotionFcn = [];
        f.WindowButtonUpFcn = [];
        if isvalid(pickSignalLine)
            delete(pickSignalLine);
        end
        if isvalid(pickEnergyLine)
            delete(pickEnergyLine);
        end
        pickSignalLine = gobjects(0);
        pickEnergyLine = gobjects(0);
        pickButton.Text = "Pick arrival";
        pickInstruction.Text = "Select a row, then click Pick arrival.";
    end

    function loadSelectedSignal()
        if selectedRow == cachedRow
            return
        end

        binPath = filePaths(selectedRow);
        if strlength(binPath) == 0
            error("viewVelocitySignals:UnavailableRawFile", ...
                "File %s cannot be loaded: %s.", ...
                string(sequenceInfo.File(selectedRow)), string(sequenceInfo.RawFileStatus(selectedRow)))
        end
        jsonPath = replace(binPath, ".bin", ".json");
        header = jsondecode(fileread(jsonPath));
        Fs = header.ActiveAcousticInfos.SamplingFrequency_MHz_ * 1e6;
        if highCutoff_Hz >= Fs / 2
            error("viewVelocitySignals:CutoffAboveNyquist", ...
                "High cutoff %.0f Hz must be below the Nyquist frequency %.0f Hz for File %s.", ...
                highCutoff_Hz, Fs / 2, string(sequenceInfo.File(selectedRow)))
        end

        % S0-R0 is the first active source and first active receiver in the file.
        % The Excel table identifies acquisitions, not channel indices.
        signal = load_data(char(binPath), 1, 1, 1);
        cachedRaw = squeeze(signal);
        cachedFiltered = squeeze(bandpassFilter(signal, Fs, lowCutoff_Hz, highCutoff_Hz, filterOrder));
        cachedEnergy = sqrt(movmean(cachedFiltered.^2, energyWindowSamples));
        cachedFs = Fs;
        cachedRow = selectedRow;
    end

    function synchronizeEnergyXLimits(signalXLimits)
        if isvalid(xLimitListener) && isvalid(axEnergy)
            axEnergy.XLim = signalXLimits;
        end
    end
end

function plotTitle = makeTitle(row, Fs, lowCutoff_Hz, highCutoff_Hz)
plotTitle = sprintf("File %s | %s | %s | %s | %s mm | S0-R0 | Fs %.3f MHz | %.0f-%.0f Hz", ...
    string(row.File), string(row.Frequency), string(row.Block), string(row.Axis), ...
    string(row.Distance), Fs / 1e6, lowCutoff_Hz, highCutoff_Hz);
end

function parentDir = findParentWithFolders(startDir, requiredFolderNames)
requiredFolderNames = string(requiredFolderNames(:));
currentDir = string(startDir);
while true
    if all(arrayfun(@(folderName) isfolder(fullfile(currentDir, folderName)), requiredFolderNames))
        parentDir = char(currentDir);
        return
    end
    nextDir = string(fileparts(currentDir));
    if nextDir == currentDir
        error("Could not find a parent directory containing: %s", strjoin(requiredFolderNames, ", "))
    end
    currentDir = nextDir;
end
end
