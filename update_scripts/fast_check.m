%



% Adapt the path depending on the location of this file

%% Initialization

close all
clearvars
clc

% Get the directory separator of the system
slash = filesep;

% Add all subfolders to the path
filePath = matlab.desktop.editor.getActiveFilename;
scriptFolder = fileparts(filePath);
addpath(genpath(scriptFolder))

clear filePath

%% Directories and data

% Data used for the testing, outside of the git (several gb)
experimentDirectory = fullfile(scriptFolder, ".." + slash + ".." + slash + "Test_experiment");
dataDirectory = fullfile(experimentDirectory, "Data");
rawDataDirectory = fullfile(dataDirectory, "Raw");
processedDataDirectory = fullfile(dataDirectory, "Processed");
plattenDirectory = fullfile(experimentDirectory, "Setup", "Plattens");

% Add the whole FracMonitoring package
fracMonitoringDirectory = fullfile(scriptFolder, "..");
addpath(genpath(fracMonitoringDirectory))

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
[metadata, data] = getAcousticsData(rawDataDirectory, numseq, plattenDirectory);

%% Filter

% Do the grid filter and open the GUI so the user can explore the signal
% and filtering

Fs = metadata(1).ActiveAcoustic.SamplingFrequency_MHz_ * 1e6;

dataFiltGrid = gridFilter(data, lowFreq, highFreq, numFreq, Fs, order);

guiAcousticViewer(data, dataFiltGrid, lowFreq, highFreq, numFreq)


%% Show Signal-to-Noise matrix

% Unfiltered
    % Without endnoise    
    [normAll, h_SNR]  = signal_strength(squeeze(data(:,:,:,:)),1);

    % With endoise
    [normAll, h_SNR]  = signal_strength(squeeze(data(:,:,:,:)),endnoise);

    % Without endnoise    
    [normAll, h_SNR]  = signal_strength(squeeze(dataFiltGrid{2,2}),1);
    % With endoise
    [normAll, h_SNR]  = signal_strength(squeeze(dataFiltGrid{2,2}),endnoise);



