%
% Adapt the path depending on the location of this file
% NOT MAINTAINED MIGHT NOT WORK ANYMORE
% USE FILTERSIGNALS INSTEAD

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
processedDataDirectory = fullfile(dataDirectory, "Processed");
setupDirectory = fullfile(experimentDirectory, "Setup");

localPositionsPath = fullfile(setupDirectory, "plattens_local_map.xlsx");
plattenLocationsPath = fullfile(setupDirectory, "platten_locations.xlsx");
loadOptions = buildLoadOptions(localPositionsPath, plattenLocationsPath);

%% Filter options

lowFreq = [1e5 2e5];
highFreq = [8e5 1.2e6];
numFreq = 5;
order = 4;
endnoise = 800;

%% Load the acoustic data

numseq = 1;
[metadata, data] = getAcousticsData( ...
    rawDataDirectory, ...
    numseq, ...
    loadOptions{:});

[sourceIndices, receiverIndices, sourceLabels, receiverLabels] = ...
    getActiveChannelSelection(metadata, size(data, 3), size(data, 4));

%% Filter

Fs = metadata(1).ActiveAcoustic.SamplingFrequency_MHz_ * 1e6;
dataFiltGrid = gridFilter(data, lowFreq, highFreq, numFreq, Fs, order);

guiAcousticViewer(data, dataFiltGrid, lowFreq, highFreq, numFreq, ...
    'sourceIndices', sourceIndices, ...
    'receiverIndices', receiverIndices, ...
    'sourceLabels', sourceLabels, ...
    'receiverLabels', receiverLabels)

%% Show Signal-to-Noise matrix

hRaw = figure('Name', 'Signal strength raw');
signal_strength(extractSequenceCube(data, 1, sourceIndices, receiverIndices), 1, hRaw);
applyStrengthAxisLabels(hRaw, sourceLabels, receiverLabels);

hRawNoise = figure('Name', 'Signal strength raw without early noise');
signal_strength(extractSequenceCube(data, 1, sourceIndices, receiverIndices), endnoise, hRawNoise);
applyStrengthAxisLabels(hRawNoise, sourceLabels, receiverLabels);

hFilt = figure('Name', 'Signal strength filtered');
signal_strength(extractSequenceCube(dataFiltGrid{2,2}, 1, sourceIndices, receiverIndices), 1, hFilt);
applyStrengthAxisLabels(hFilt, sourceLabels, receiverLabels);

hFiltNoise = figure('Name', 'Signal strength filtered without early noise');
signal_strength(extractSequenceCube(dataFiltGrid{2,2}, 1, sourceIndices, receiverIndices), endnoise, hFiltNoise);
applyStrengthAxisLabels(hFiltNoise, sourceLabels, receiverLabels);

%% Local functions

function [sourceIndices, receiverIndices, sourceLabels, receiverLabels] = getActiveChannelSelection(metadata, nSrc, nRcv)
transducers = metadata.myTransducers;
sourceChannels = double(transducers.channel(transducers.type == 'S'));
receiverChannels = double(transducers.channel(transducers.type == 'R'));

[sourceIndices, sourceLabels] = mapChannelsToDataIndices(sourceChannels, nSrc, 'fast_check:SourceChannelOutOfRange');
[receiverIndices, receiverLabels] = mapChannelsToDataIndices(receiverChannels, nRcv, 'fast_check:ReceiverChannelOutOfRange');
end

function [indices, labels] = mapChannelsToDataIndices(channels, dimSize, errorId)
channels = unique(double(channels(:)), 'stable');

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
    error('fast_check:IncompleteSetupFiles', ...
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
