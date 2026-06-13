function [header, signals] = getAcousticsData(datapath, maxNumSequences, varargin)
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
%   varargin         - Optional name-value inputs:
%                      "localPositionsFile" and "plattenLocationsFile"
%
% OUTPUTS:
%   acousticParam - Struct array containing metadata and sequence indices
%   signals  - 4D array [sequence, time, source, receiver]
%
% Notes:
%   - JSON files are sorted by name and paired with BIN files by stem.
%   - Once the cumulative number of loaded sequences reaches `maxNumSequences`,
%     remaining files are skipped.

%% Parse optional inputs

localPositionsFile = "";
plattenLocationsFile = "";

if ~isempty(varargin)
    if mod(numel(varargin), 2) == 1
        % Legacy third positional input kept for backward compatibility.
        varargin = varargin(2:end);
    end

    if ~isempty(varargin)
        p = inputParser;
        addParameter(p, "localPositionsFile", "", @(x) ischar(x) || isstring(x));
        addParameter(p, "plattenLocationsFile", "", @(x) ischar(x) || isstring(x));
        parse(p, varargin{:});

        localPositionsFile = string(p.Results.localPositionsFile);
        plattenLocationsFile = string(p.Results.plattenLocationsFile);
    end
end

%% List and display .json metadata files
jsonFiles = dir(fullfile(datapath, '*.json'));
jsonFileNames = string({jsonFiles.name}');
jsonFileNames = sort(jsonFileNames);
disp('JSON files found:');
fprintf('%s\n', jsonFileNames);

%% Initialization
signals = [];                   % Final signal container
numSequencesFromFile = [];      % Number of sequences per file
is_full = false;                % Flag to break all loops if limit is hit
remainingSequences = maxNumSequences;
tempheader = struct([]);

%% Process each file pair
for ifile = 1:length(jsonFileNames)

    % Paths to current JSON and BIN files
    fjson = fullfile(datapath, jsonFileNames(ifile));
    [~, fileStem] = fileparts(fjson);
    fbin = fullfile(datapath, fileStem + ".bin");

    if ~isfile(fbin)
        warning("Skipping %s because the matching BIN file was not found.", jsonFileNames(ifile));
        continue
    end

    % Load JSON header and extract active acoustic settings
    [jsonhdr, myTransducers, myPlattens, myBlock] = load_header( ...
        fjson, ...
        "localPositionsFile", localPositionsFile, ...
        "plattenLocationsFile", plattenLocationsFile);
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
                warningText = "Max total number of sequences were loaded. Following bin files were incompletely loaded or skipped: " + string(fileStem) + ".bin";
                for ibin = ifile+1:length(jsonFileNames)
                    [~, nextStem] = fileparts(jsonFileNames(ibin));
                    warningText = warningText + " / " + string(nextStem) + ".bin";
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
if all(arrayfun(@(i) isequal(tempheader(1), tempheader(i)), 2:numel(tempheader)))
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
            if ~contains(outputText, 'trying to read non-existent sequences') && ...
               ~contains(outputText, 'trying to read non-existant sequences') && ...
               ~isempty(dataout)
                success = true;
            end
        catch
            % Suppress warnings on expected out-of-bounds errors
        end
    end

end
