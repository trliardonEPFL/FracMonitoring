function [header, signals] = getAcousticsData(datapath, maxNumSequences, plattenDirectory)
% getAcousticsData - Load acoustic sequences and metadata from JSON/BIN files
%
% GEL - EPFL - 2025 | Tristan Liardon
%
% This function loads up to `maxNumSequences` sequences from binary (.bin)
% files and corresponding metadata from JSON (.json) files in a given directory.
% Metadata is parsed from the JSON headers, while time-series acoustic signals
% are extracted from the binary files.
%
% INPUTS:
%   datapath         - Path to folder containing paired .json and .bin files
%   maxNumSequences  - Maximum number of sequences to load
%   plattenDirectory - Location of the holes positions in the plattens
%
% OUTPUTS:
%   acousticParam - Struct array containing metadata and sequence indices
%   signals  - 4D array [sequence, time, source, receiver]
%
% Notes:
%   - Files are read in the order returned by `dir`.
%   - Once the cumulative number of loaded sequences reaches `maxNumSequences`,
%     remaining files are skipped.

%% Parameters
slash = filesep;

%% List and display .json metadata files
jsonFiles = dir(fullfile(datapath, '*.json'));
jsonFileNames = {jsonFiles.name};
disp('JSON files found:');
fprintf('%s\n', jsonFileNames{:});

%% List and display .bin signal files
binFiles = dir(fullfile(datapath, '*.bin'));
binFileNames = {binFiles.name};
disp('BIN files found:');
fprintf('%s\n', binFileNames{:});

%% Initialization
signals = [];                   % Final signal container
numSequencesFromFile = [];      % Number of sequences per file
tempMetadata = [];              % Temporary metadata storage
is_full = false;                % Flag to break all loops if limit is hit
remainingSequences = maxNumSequences;

%% Process each file pair
for ifile = 1:length(jsonFileNames)

    % Paths to current JSON and BIN files
    fjson = strcat(datapath, slash, jsonFileNames{ifile});
    fbin  = strcat(datapath, slash, binFileNames{ifile});

    % Load JSON header and extract active acoustic settings
    [jsonhdr, myTransducers, myPlattens, myBlock] = load_header(fjson,plattenDirectory);
    tempheader(ifile).ActiveAcoustic = jsonhdr.ActiveAcousticInfos;
    tempheader(ifile).jsonheader = jsonhdr;
    tempheader(ifile).myTransducers = myTransducers;
    tempheader(ifile).myPlattens = myPlattens;
    tempheader(ifile).myBlock = myBlock;

    % Read key acquisition parameters
    ns = jsonhdr.ActiveAcousticInfos.NumberOfSources;
    nr = jsonhdr.ActiveAcousticInfos.NumberOfReceivers;

    % Load sequences from binary file
    % Track the number of sequences to load
    dataseq = [];
    for isequence = 1:remainingSequences

        [dataout, success] = safe_load_data(fbin, isequence, 1:ns, 1:nr);

        if ~success
            break % No more sequences in this file
        else
            dataseq = [dataseq; dataout];
            remainingSequences = maxNumSequences - size(signals,1) - size(dataseq,1);

            if remainingSequences < 1
                % Stop loading if limit is reached
                warningText = "Max total number of sequences were loaded. Following bin files were incompletely loaded or skipped: " + binFileNames{ifile};
                for ibin = ifile+1:length(binFileNames)
                    warningText = warningText + " / " + binFileNames{ibin};
                end
                warning(warningText)
                is_full = true;
                break
            end
        end
    end

    % Store loaded sequences
    numSequencesFromFile = [numSequencesFromFile, size(dataseq,1)];
    signals = [signals; dataseq];

    if is_full, break; end

end

%% Finalize outputs

disp("Sequences loaded: " + num2str(size(signals,1)));

% Determine whether metadata are identical across all JSON files
if all(arrayfun(@(i) isequal(tempheader(1), tempheader(1)), 2:numel(tempheader)))
    disp("Metadata are the same from all JSON");
    header = tempheader(1);
    header.sequences = [1, size(signals,1)];
else
    disp("Acoustics metadata are not the same from all JSON");
    header = tempheader; % Output all the different JSON data
    % Get the sequences to which each JSON corresponds
    tempseq = [1, numSequencesFromFile(1)];
    for ifile = 2:length(jsonFileNames)
        offset = sum(numSequencesFromFile(1:ifile-1));
        tempseq = [tempseq; offset + [1, numSequencesFromFile(ifile)]];
    end
    % Add the sequences to the outputs
    header = arrayfun(@(i) setfield(header(i), 'sequences', tempseq(i, :)), 1:numel(header));

end

%% Function

% Safely try to load a data sequence. Stops without error if no more
% sequence
    function [dataout, success] = safe_load_data(filename, sequence, sources, receivers)
        dataout = [];
        success = false;
        try
            outputText = evalc('dataout = load_data(filename, sequence, sources, receivers);');
            if ~contains(outputText, 'trying to read non-existant sequences')
                success = true;
            end
        catch
            % Suppress warnings on expected out-of-bounds errors
        end
    end

end