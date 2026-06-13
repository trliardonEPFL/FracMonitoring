%
% Adapt the path depending on the location of this file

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
processedDataDirectory = fullfile(dataDirectory, "Processed");
setupDirectory = fullfile(experimentDirectory, "Setup");

localPositionsPath = fullfile(setupDirectory, "plattens_local_map.xlsx");
plattenLocationsPath = fullfile(setupDirectory, "platten_locations.xlsx");

assert(isfile(localPositionsPath), "Local positions file not found: %s", localPositionsPath);
assert(isfile(plattenLocationsPath), "Platten locations file not found: %s", plattenLocationsPath);

%% Filter options

% Define the frequencies for filtering the signal
% Range of for the lowpass and the high pass

lowFreq = [1e5 2e5];
highFreq = [8e5 1.2e6];
numFreq = 5; % Number of frequencies in the frequency interval (minimum 2)
order = 4;

% Number of datapoints with electro-magnetic noise at the beginning
endnoise = 800;

%% Load the acoustic data

% Load only only 1 sequence
% Has to be specified as it uses getAcousticsData that uses this
% information
numseq = 1;
[metadata, data] = getAcousticsData( ...
    rawDataDirectory, ...
    numseq, ...
    "localPositionsFile", localPositionsPath, ...
    "plattenLocationsFile", plattenLocationsPath);

%% Filter

% Do the grid filter and open the GUI so the user can explore the signal
% and filtering

Fs = metadata(1).ActiveAcoustic.SamplingFrequency_MHz_ * 1e6;

dataFiltGrid = gridFilter(data, lowFreq, highFreq, numFreq, Fs, order);

guiAcousticViewer(data, dataFiltGrid, lowFreq, highFreq, numFreq)


%% Show Signal-to-Noise matrix

% Unfiltered
    % Without endnoise    
    signal_strength(squeeze(data(:,:,:,:)),1);

    % With endoise
    signal_strength(squeeze(data(:,:,:,:)),endnoise);

    % Without endnoise    
    signal_strength(squeeze(dataFiltGrid{2,2}),1);
    % With endoise
    signal_strength(squeeze(dataFiltGrid{2,2}),endnoise);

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



