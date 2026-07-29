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
setupDirectory = fullfile(experimentDirectory, "Setup");

%% [USER INPUT] - signal viewer options

% Name of the Excel acquisition table in Setup.  Set this to "" to select
% the file interactively when the script starts.
sequenceInfoFilename = "sequences_infos.xlsx";

% Fixed bandpass cutoffs used for every selected signal [Hz].
lowCutoff_Hz = 2e5;
highCutoff_Hz = 1.2e6;

% Butterworth filter order.
filterOrder = 4;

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
launchVelocitySignalViewer(sequenceInfo, filePaths, lowCutoff_Hz, highCutoff_Hz, filterOrder)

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

function launchVelocitySignalViewer(sequenceInfo, filePaths, lowCutoff_Hz, highCutoff_Hz, filterOrder)
if ~isscalar(lowCutoff_Hz) || ~isscalar(highCutoff_Hz) || lowCutoff_Hz <= 0 || highCutoff_Hz <= lowCutoff_Hz
    error("viewVelocitySignals:InvalidCutoffs", "Specify positive cutoffs with lowCutoff_Hz < highCutoff_Hz.")
end

selectedRow = 1;
cachedRow = NaN;
cachedRaw = [];
cachedFiltered = [];
cachedFs = NaN;

f = uifigure("Name", "Velocity signal viewer (S0-R0)", "Position", [100 100 1280 680]);
uilabel(f, "Position", [20 640 430 22], ...
    "Text", sprintf("S0-R0 | fixed bandpass: %.0f - %.0f Hz", lowCutoff_Hz, highCutoff_Hz));

tableWidth = 410;
uitable(f, "Data", sequenceInfo, "Position", [20 30 tableWidth 600], ...
    "ColumnEditable", false, "CellSelectionCallback", @selectRow);

uilabel(f, "Position", [465 640 80 22], "Text", "Start idx");
startField = uieditfield(f, "numeric", "Position", [540 640 85 22], "Value", 1);
uilabel(f, "Position", [650 640 75 22], "Text", "End idx");
endField = uieditfield(f, "numeric", "Position", [715 640 85 22], "Value", 1);

ax = uiaxes(f, "Position", [465 55 780 555]);
xlabel(ax, "Sample index")
ylabel(ax, "Amplitude")
title(ax, "Loading selected acquisition...")

startField.ValueChangedFcn = @(~, ~) updatePlot();
endField.ValueChangedFcn = @(~, ~) updatePlot();
updatePlot()

    function selectRow(~, event)
        if isempty(event.Indices)
            return
        end
        selectedRow = event.Indices(1);
        updatePlot()
    end

    function updatePlot()
        try
            loadSelectedSignal();
        catch exception
            cla(ax)
            title(ax, "Could not load selected acquisition")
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
            cla(ax)
            title(ax, "Invalid time window")
            return
        end

        plot(ax, startIndex:endIndex, cachedRaw(startIndex:endIndex), "Color", [0.75 0.75 0.75]); hold(ax, "on")
        plot(ax, startIndex:endIndex, cachedFiltered(startIndex:endIndex), "k", "LineWidth", 1); hold(ax, "off")
        legend(ax, {"Raw", "Filtered"}, "Location", "best")
        title(ax, makeTitle(sequenceInfo(selectedRow, :), cachedFs, lowCutoff_Hz, highCutoff_Hz))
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
        cachedFs = Fs;
        cachedRow = selectedRow;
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
