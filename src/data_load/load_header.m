function [json_header, activeTransd, myPlattens, myBlock, varargout] = load_header(filename)
% load_header — Load sample/block geometry, plattens, and transducers from a JSON header
%
% GEL - EPFL - 2025 | Tristan Liardon
%
% This function parses a single experiment header (.json) to construct:
%   - the sample block (dimensions converted from mm to m),
%   - the set of plattens (plate faces/IDs),
%   - active acoustic transducers (sources/receivers),
%   - optionally, passive transducers (from passive block or continuous acquisition fallback).
%
% The parser is robust to field-name variations across JSON versions
% (e.g., "Passive acoustic infos" vs "PassiveAcousticInfos", "Piezo SN" vs "PiezoSN"),
% and to empty/missing sections. When no sensors are present, empty Transducers arrays
% are returned so downstream code can handle absence gracefully.
%
% INPUTS:
%   filename     — Path to the .json metadata file (string/char)
%
% OUTPUTS:
%   json_header  — Raw struct returned by jsondecode (metadata as-is)
%   activeTransd — Transducers object array for active acoustics (may be empty)
%   myPlattens   — Platten object array (may be empty)
%   myBlock      — SampleBlock object with [E, N, T] in meters
%   varargout{1} — (optional) passive Transducers object array (may be empty)
%
% Notes:
%   - Block dimensions default to 250 mm for any missing/NaN field.
%   - Passive transducers are first searched under
%       "PassiveAcousticInfos.ArraySensorPositions" (and variants).
%     If none are found, the function falls back to
%       "Continuous acquisition.Array sensor positions" (and variants).
%   - Field-name normalization uses matlab.lang.makeValidName and alias lists.
%   - Returns empty object arrays (e.g., Transducers.empty(0,1)) when sections are absent.
%   - Depends on project classes: SampleBlock, Platten, Transducers.
%
% Example:
%   [hdr, act, plats, blk, pass] = load_header('path/to/header.json');

%% 1) Load JSON

json_header = jsondecode(fileread(filename));

%% 2) Build SampleBlock (mm -> m) with sane defaults if missing

E_mm = get_any_path_num(json_header, ...
    {'TestInfos.BlockDimensions_mm_.E_W_mm_', 'Test infos.Block dimensions [mm].E-W [mm]'}, NaN);
N_mm = get_any_path_num(json_header, ...
    {'TestInfos.BlockDimensions_mm_.N_S_mm_', 'Test infos.Block dimensions [mm].N-S [mm]'}, NaN);
T_mm = get_any_path_num(json_header, ...
    {'TestInfos.BlockDimensions_mm_.T_B_mm_', 'Test infos.Block dimensions [mm].T-B [mm]'}, NaN);

E_m = fallback_mm_to_m(E_mm, 250);
N_m = fallback_mm_to_m(N_mm, 250);
T_m = fallback_mm_to_m(T_mm, 250);

myBlock = SampleBlock([E_m, N_m, T_m]);

%% 3) Plattens (array of plate faces/IDs used in active acoustics)

arrayPlatten = get_any_path(json_header, ...
    {'ActiveAcousticInfos.ArrayPlattenPosition', ...
     'Active acoustic infos.Array platten position'}, []);

if ~isempty(arrayPlatten)
    nP = numel(arrayPlatten);
    myPlattens = Platten.empty(nP, 0);
    for i = 1:nP
        tmpID   = get_any(arrayPlatten(i), {'Platten','Platen'}, 'X');   % ID/label
        tmpFace = get_any(arrayPlatten(i), {'Position'}, 'X');           % face/side
        myPlattens(i) = Platten(tmpID, tmpFace, myBlock);
    end
else
    myPlattens = Platten.empty(0, 1);
end

%% 4) Active transducers (sources/receivers used in active acquisition)

activeTransd = Transducers.empty(0, 1);  % default empty

arrayPiezo = get_any_path(json_header, ...
    {'ActiveAcousticInfos.ArrayPiezoPosition', ...
     'Active acoustic infos.Array piezo position'}, []);

if ~isempty(arrayPiezo)
    hasSN = arrayfun(@(s) ~isempty(get_any(s, {'PiezoSN','Piezo SN','Piezo_SN'}, '')), arrayPiezo);
    filtered = arrayPiezo(hasSN);
    nA = numel(filtered);

    if nA > 0
        serial      = zeros(nA,1);
        type        = blanks(nA)';     % 'S' or 'R'
        channel     = zeros(nA,1);
        plattenChar = blanks(nA)';     % single-character label when applicable
        local_id    = zeros(nA,1);
        orientation = zeros(nA,1);

        for i = 1:nA
            t = filtered(i);
            sn   = strtrim(get_any(t, {'PiezoSN','Piezo SN','Piezo_SN'}, 'NaN'));
            typ  = get_any(t, {'Type'}, 'S');
            ch   = strtrim(get_any(t, {'Channel'}, 'NaN'));
            plt  = get_any(t, {'Platten','Platen'}, 'X');
            pos  = strtrim(get_any(t, {'Position'}, 'NaN'));
            ori  = get_any(t, {'Orientation'}, '0'); % keep string to allow 'pi'

            serial(i)      = str2double(sn);
            type(i)        = char(typ(1));
            channel(i)     = str2double(ch);
            if ischar(plt) || isstring(plt), plattenChar(i) = char(plt(1)); else, plattenChar(i) = 'X'; end
            local_id(i)    = str2double(pos);
            orientation(i) = str2num(ori); %#ok<ST2NM>
        end

        activeTransd = Transducers(serial, type, channel, plattenChar, local_id, orientation);
    end
end

%% 5) Passive transducers (optional output: varargout{1})

% Priority:
% (a) PassiveAcousticInfos.ArraySensorPositions
% (b) Continuous acquisition.Array sensor positions     [fallback]

if nargout > 4
    varargout = cell(1,1);
    varargout{1} = Transducers.empty(0,1); % default empty

    % (a) Passive block
    passive_list = get_any_path(json_header, ...
        {'PassiveAcousticInfos.ArraySensorPositions', ...
         'Passive acoustic infos.Array sensor positions'}, []);

    % (b) Fallback to Continuous acquisition
    if isempty(passive_list)
        passive_list = get_any_path(json_header, { ...
            'ContinuousAcquisition.ArraySensorPositions', ...
            'Continuous acquisition.Array sensor positions', ...
            'Continuous_acquisition.Array sensor positions', ...
            'Continuous_x0020_acquisition.Array_x0020_sensor_x0020_positions' ...
            }, []);
    end

    if ~isempty(passive_list)
        nP = numel(passive_list);
        serial      = zeros(nP,1);
        type        = repmat('R', nP, 1);     % passive = receivers
        channel     = zeros(nP,1);
        plattenChar = blanks(nP)';            % single-character label
        local_id    = zeros(nP,1);
        orientation = zeros(nP,1);

        for i = 1:nP
            t   = passive_list(i);
            sn  = strtrim(get_any(t, {'PiezoSN','Piezo SN','Piezo_SN'}, 'NaN'));
            ch  = strtrim(get_any(t, {'Channel'}, 'NaN'));
            plt = get_any(t, {'Platen','Platten','Platen_'}, 'X');
            pos = strtrim(get_any(t, {'Position'}, 'NaN'));

            serial(i)      = str2double(sn);
            channel(i)     = str2double(ch);
            if ischar(plt) || isstring(plt), plattenChar(i) = char(plt(1)); else, plattenChar(i) = 'X'; end
            local_id(i)    = str2double(pos);
            orientation(i) = 0; % convention for passive
        end

        varargout{1} = Transducers(serial, type, channel, plattenChar, local_id, orientation);
    end
end

end
%% Helpers

function out = get_any(s, names, defaultVal)
% Return the first existing field value among candidate names from struct s.
% Tries exact name; if missing, also tries matlab.lang.makeValidName(name).
    out = [];
    for k = 1:numel(names)
        nm = names{k};
        if isfield(s, nm)
            out = s.(nm); return;
        end
        alt = matlab.lang.makeValidName(nm);
        if isfield(s, alt)
            out = s.(alt); return;
        end
    end
    if isempty(out), out = defaultVal; end
end

function out = get_any_path(S, pathCandidates, defaultVal)
% Resolve nested fields from S using any of the dotted path candidates.
% Example: 'ActiveAcousticInfos.ArrayPiezoPosition'
    for p = 1:numel(pathCandidates)
        parts = split(pathCandidates{p}, '.');
        cur = S; ok = true;
        for i = 1:numel(parts)
            nm = parts{i};
            if isfield(cur, nm)
                cur = cur.(nm);
            else
                alt = matlab.lang.makeValidName(nm);
                if isfield(cur, alt)
                    cur = cur.(alt);
                else
                    ok = false; break;
                end
            end
        end
        if ok
            out = cur; return;
        end
    end
    out = defaultVal;
end

function val = get_any_path_num(S, pathCandidates, defaultVal)
% Like get_any_path, but ensures a numeric return (NaN if not convertible).
    v = get_any_path(S, pathCandidates, defaultVal);
    if isempty(v), v = defaultVal; end
    if ~isnumeric(v)
        v = str2double(string(v));
    end
    if isnan(v), v = defaultVal; end
    val = v;
end

function meters = fallback_mm_to_m(mmValue, default_mm)
% Convert mm to m; if input is empty/NaN, use default_mm (in mm).
    if isempty(mmValue) || isnan(mmValue)
        mmValue = default_mm;
    end
    meters = mmValue * 1e-3;
end
