function [json_header,activeTransd,myPlattens,myBlock,varargout] = load_header(filename,plattenDirectory)
%
% Load the JSON and create the following objects
%  - Block
%  - Platten
%  - Transducers (for passive if specified)
%
% Last modification : 2020.11.18 - output also the passive transducers

% Get the JSON content in a structure
json_header = jsondecode(fileread(filename));

% Convert block dimensions to meters
length_E = json_header.TestInfos.BlockDimensions_mm_.E_W_mm_*1E-3;
length_N = json_header.TestInfos.BlockDimensions_mm_.N_S_mm_*1E-3;
length_T = json_header.TestInfos.BlockDimensions_mm_.T_B_mm_*1E-3;
for direc = ['E','N','T']
    if isempty(eval(['length_' direc]))
        eval(['length_' direc ' = 250;'])
    end
end

% Create the block object
myBlock = SampleBlock([length_E, length_N, length_T]);

%%% Plattens

% Create empty array
n_platten = length(json_header.ActiveAcousticInfos.ArrayPlattenPosition);
myPlattens = Platten.empty(n_platten,0);

% Fill the plattens array
for i_platten = 1:n_platten
    tmpID = json_header.ActiveAcousticInfos.ArrayPlattenPosition(i_platten).Platten;
    tmpPos = readmatrix(fullfile(plattenDirectory, tmpID + ".csv" ));
    tmpFace = json_header.ActiveAcousticInfos.ArrayPlattenPosition(i_platten).Position;
    tmpPlatten = Platten(tmpID,tmpFace,myBlock,tmpPos);
    myPlattens(i_platten) = tmpPlatten;
end

%%% Active transducers

% Number of transducers
ns = json_header.ActiveAcousticInfos.NumberOfSources;
nr = json_header.ActiveAcousticInfos.NumberOfReceivers;
n_transd = ns+nr;

% Create empty arrays for transducers info
serial = zeros(n_transd,1);
type = blanks(n_transd)';
channel = zeros(n_transd,1);
platten = blanks(n_transd)';
local_id = zeros(n_transd,1);
orientation = zeros(n_transd,1);

% Fill the transducers array
for i_transd = 1:n_transd
    transd_info = json_header.ActiveAcousticInfos.ArrayPiezoPosition(i_transd);
    serial(i_transd) = str2double(transd_info.PiezoSN);
    type(i_transd) = transd_info.Type;
    channel(i_transd) = str2double(transd_info.Channel);
    platten(i_transd) = transd_info.Platten;
    local_id(i_transd) = str2double(transd_info.Position);
    orientation(i_transd) = str2num(transd_info.Orientation); % keep str2num to properly read 'pi'
end

% Create transducers object
activeTransd = Transducers(serial,type,channel,platten,local_id,orientation);

%%% Passive transducers

n_transd_p = length(json_header.PassiveAcousticInfos.ArraySensorPositions);

if  n_transd_p > 0

    % Create empty arrays for transducers info
    serial = zeros(n_transd_p,1);
    type = blanks(n_transd_p)';
    channel = zeros(n_transd_p,1);
    platen = blanks(n_transd_p)';
    local_id = zeros(n_transd_p,1);
    orientation = zeros(n_transd_p,1);

    % Fill the transducers info array
    for i = 1:n_transd_p
        transd_info = json_header.PassiveAcousticInfos.ArraySensorPositions(i);
        serial(i) = str2double(transd_info.PiezoSN);
        type(i) = 'R';
        channel(i) = str2double(transd_info.Channel);
        platen(i) = transd_info.Platen;
        local_id(i) = str2double(transd_info.Position);
        orientation(i) = 0; % keep str2num to properly read 'pi'
    end

    % Create the variable argment output
    varargout = cell(1,1);

    % Create the passive transducers object
    if length(varargout)==1
        varargout{1} = Transducers(serial,type,channel,platen,local_id,orientation);
    end
end

end
