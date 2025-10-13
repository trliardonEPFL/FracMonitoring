function  [dataout, varargout] = load_data(filename, sequences, sources, receivers, varargin)
% load_data - Load acoustic data from binary file with header metadata
%
%   [dataout, nq] = load_data(filename, json, sequences, sources, receivers)
%
%   Loads acoustic waveform data for selected sequences, sources, and receivers
%   from a binary file. The function uses metadata from a corresponding JSON header
%   file to correctly interpret the binary format and dimensions.
%
%   INPUTS:
%     filename   : Path to .bin data file
%     sequences  : Vector of acquisition sequence indices to load
%     sources    : Vector of source indices to extract
%     receivers  : Vector of receiver indices to extract
%     varargin   : (Optional) [tMin tMax] time limits to crop traces (not implemented)
%
%   OUTPUTS:
%     dataout    : 4D array [sequence, time, source, receiver]
%     nq         : (Optional) total number of sequences in the file
%
%   NOTE:
%     - Data format (int16 or double) is inferred from recording date
%     - Handles multi-sequence extraction and source/receiver sub-selection
%     - Requires `textprogressbar` utility for progress display

% Determine header file path from .bin filename
fjson = strrep(filename, '.bin', '.json');
if ~isfile(fjson)
    disp('no corresponding header file found');
    return
end

% Read JSON header for data structure info
jsonhdr = jsondecode(fileread(fjson));
np = jsonhdr.ActiveAcousticInfos.NumberOfPoints;
ns = jsonhdr.ActiveAcousticInfos.NumberOfSources;
nr = jsonhdr.ActiveAcousticInfos.NumberOfReceivers;

% Infer data type based on acquisition date
recdate = datetime(jsonhdr.TestInfos.Date_Time, 'InputFormat', 'yyyy-MM-dd;HH:mm:ss');
if (recdate.Year >= 2019 && recdate.Month >= 10) || (recdate.Year >= 2020)
    databytes = 2;   % int16 format (2 bytes)
else
    databytes = 8;   % double format (8 bytes)
end

% Calculate size of one sequence in bytes
seqsize = ns * nr * np * databytes;

% Open binary file and read initial header size (stored as one double)
fid = fopen(filename, 'r');
hdrsize = (fread(fid, 1, 'double') + 1) * 8;

% Check total file size to validate integrity
binstats = dir(filename);
if ~isequal(mod(binstats.bytes, seqsize), hdrsize)
    disp('incomplete acquisition sequence');
end

% Determine total number of available sequences
nq = floor(binstats.bytes / seqsize);
qq = length(sequences);  % number of sequences to load

% Validate sequence indices
if any(sequences > nq)
    disp('trying to read non-existent sequences');
    return
end

% Move file pointer to start of first desired sequence
fseek(fid, hdrsize + (sequences(1) - 1) * seqsize, 'bof');

% Preallocate array to hold extracted data
% Dimensions: [sequence, time, receiver, source]
datatmp2 = zeros(qq, np, length(receivers), length(sources));

% Display text progress bar
textprogressbar('loading sequences:    ');

% Loop over sequences and extract data
for ii = 1:qq
    fseek(fid, hdrsize + (sequences(ii) - 1) * seqsize, 'bof');

    if databytes == 8
        % Read double-precision data
        datatmp1 = fread(fid, [np, nr * ns], 'double');
    elseif databytes == 2
        % Read int16 and convert to scaled double
        dataI16 = fread(fid, [np, nr * ns], 'int16=>double');
        datatmp1 = dataI16 * 2^-3 / (2^12 - 1);
    end

    % Reshape and extract only desired sources and receivers
    datatmp1 = reshape(datatmp1, np, nr, ns);
    datatmp2(ii, :, :, :) = datatmp1(:, receivers, sources);

    % Update progress bar
    pgrs = floor(ii / qq * 100);
    textprogressbar(pgrs);
end

textprogressbar(' done');
fclose(fid);

% Reorder dimensions to [sequence, time, source, receiver]
dataout = permute(datatmp2, [1 2 4 3]);

% Optional second output: total number of sequences
varargout = {nq};
end

