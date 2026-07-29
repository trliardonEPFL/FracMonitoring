function [json_header, activeTransd, myPlattens, myBlock, varargout] = load_header(filename, varargin)
% load_header
% -------------------------------------------------------------------------
% Load sample/block geometry, plattens, and transducers from a JSON header.
%
% Legacy mode:
%   [hdr, active, plattens, block, passive] = load_header(jsonFilename)
%
% New mode:
%   [hdr, active, plattens, block, passive, sensorGeometry] = load_header( ...
%       jsonFilename, ...
%       "localPositionsFile", localPositionsFile, ...
%       "plattenLocationsFile", plattenLocationsFile)
%
% In legacy mode:
%   - plattens are built from JSON only using legacy Platten geometry
%   - transducers are built from JSON metadata only
%
% In new mode:
%   - metadata still comes from JSON
%   - local hole geometry and global XYZ coordinates come from Excel
%   - plattens are built with explicit holeIds / xyHoles
%   - transducers are built with stored xyzPosition
%
% Outputs:
%   json_header   raw JSON struct
%   activeTransd  Transducers object
%   myPlattens    array of Platten objects
%   myBlock       SampleBlock object
%   varargout{1}  passive Transducers object, if requested
%   varargout{2}  sensorGeometry table, if requested and in new mode
% -------------------------------------------------------------------------

%% 0) Parse inputs

p = inputParser;
p.FunctionName = "load_header";

addRequired(p, "filename", @(x) ischar(x) || isstring(x));
addParameter(p, "localPositionsFile", "", @(x) ischar(x) || isstring(x));
addParameter(p, "plattenLocationsFile", "", @(x) ischar(x) || isstring(x));

parse(p, filename, varargin{:});

filename = string(p.Results.filename);
localPositionsFile = string(p.Results.localPositionsFile);
plattenLocationsFile = string(p.Results.plattenLocationsFile);

hasLocalPositions = strlength(localPositionsFile) > 0;
hasPlattenLocations = strlength(plattenLocationsFile) > 0;
useExcelGeometry = hasLocalPositions || hasPlattenLocations;

if xor(hasLocalPositions, hasPlattenLocations)
    error("load_header:IncompleteExcelInputs", ...
        ['Provide both "localPositionsFile" and "plattenLocationsFile", ', ...
         'or neither.']);
end

%% 1) Load JSON

json_header = jsondecode(fileread(filename));

%% 2) Build SampleBlock (mm -> m) with defaults if missing

E_mm = getAnyPathNum(json_header, ...
    {'TestInfos.BlockDimensions_mm_.E_W_mm_', 'Test infos.Block dimensions [mm].E-W [mm]'}, NaN);
N_mm = getAnyPathNum(json_header, ...
    {'TestInfos.BlockDimensions_mm_.N_S_mm_', 'Test infos.Block dimensions [mm].N-S [mm]'}, NaN);
T_mm = getAnyPathNum(json_header, ...
    {'TestInfos.BlockDimensions_mm_.T_B_mm_', 'Test infos.Block dimensions [mm].T-B [mm]'}, NaN);

E_m = fallbackMmToM(E_mm, 250);
N_m = fallbackMmToM(N_mm, 250);
T_m = fallbackMmToM(T_mm, 250);

myBlock = SampleBlock([E_m, N_m, T_m]);

%% 3) Parse metadata from JSON

plattenMeta = parsePlattenMetadataFromJson(json_header);
activeMeta = parseActiveTransducersFromJson(json_header);
passiveMeta = parsePassiveTransducersFromJson(json_header);

%% 4) Default outputs

activeTransd = Transducers.empty(0, 1);
myPlattens = Platten.empty(0, 1);
passiveTransd = Transducers.empty(0, 1);
sensorGeometry = table();

%% 5) Build plattens and transducers

if ~useExcelGeometry
    myPlattens = buildLegacyPlattens(plattenMeta, myBlock);
    activeTransd = buildTransducersFromMeta(activeMeta);

    if ~isempty(passiveMeta)
        passiveTransd = buildTransducersFromMeta(passiveMeta);
    end
else
    sensorGeometry = buildSensorGeometryTable( ...
        localPositionsFile, ...
        plattenLocationsFile, ...
        myBlock);

    myPlattens = buildPlattensFromGeometry(sensorGeometry, myBlock);

    activeXYZ = mapTransducersToXYZ(activeMeta, sensorGeometry, "active");
    activeTransd = buildTransducersFromMeta(activeMeta, "xyzPosition", activeXYZ);

    if ~isempty(passiveMeta)
        passiveXYZ = mapTransducersToXYZ(passiveMeta, sensorGeometry, "passive");
        passiveTransd = buildTransducersFromMeta(passiveMeta, "xyzPosition", passiveXYZ);
    end
end

%% 6) Optional outputs

if nargout > 4
    varargout{1} = passiveTransd;
end

if nargout > 5
    varargout{2} = sensorGeometry;
end

end

%% =========================================================================
function plattenMeta = parsePlattenMetadataFromJson(jsonHeader)

arrayPlatten = getAnyPath(jsonHeader, ...
    {'ActiveAcousticInfos.ArrayPlattenPosition', ...
     'Active acoustic infos.Array platten position'}, []);

if isempty(arrayPlatten)
    plattenMeta = table('Size', [0 2], ...
        'VariableTypes', {'string','string'}, ...
        'VariableNames', {'ID','Face'});
    return
end

nP = numel(arrayPlatten);
ID = strings(nP,1);
Face = strings(nP,1);

for i = 1:nP
    ID(i) = string(getAny(arrayPlatten(i), {'Platten','Platen'}, ''));
    Face(i) = upper(strtrim(string(getAny(arrayPlatten(i), {'Position'}, ''))));
end

isValid = ID ~= "" & Face ~= "";
plattenMeta = table(ID(isValid), Face(isValid), ...
    'VariableNames', {'ID','Face'});

end

%% =========================================================================
function activeMeta = parseActiveTransducersFromJson(jsonHeader)

arrayPiezo = getAnyPath(jsonHeader, ...
    {'ActiveAcousticInfos.ArrayPiezoPosition', ...
     'Active acoustic infos.Array piezo position'}, []);

activeMeta = makeEmptyTransducerMetaTable();

if isempty(arrayPiezo)
    return
end

hasSN = arrayfun(@(s) ~isempty(getAny(s, {'PiezoSN','Piezo SN','Piezo_SN'}, '')), arrayPiezo);
filtered = arrayPiezo(hasSN);

if isempty(filtered)
    return
end

nA = numel(filtered);

serial = zeros(nA,1);
type = strings(nA,1);
channel = zeros(nA,1);
platten = strings(nA,1);
local_id = zeros(nA,1);
orientation = zeros(nA,1);

for i = 1:nA
    t = filtered(i);

    sn = strtrim(string(getAny(t, {'PiezoSN','Piezo SN','Piezo_SN'}, 'NaN')));
    typ = string(getAny(t, {'Type'}, 'S'));
    ch = strtrim(string(getAny(t, {'Channel'}, 'NaN')));
    plt = string(getAny(t, {'Platten','Platen'}, ''));
    pos = strtrim(string(getAny(t, {'Position'}, 'NaN')));
    ori = string(getAny(t, {'Orientation'}, '0'));

    serial(i) = str2double(sn);
    type(i) = upper(extractBetween(typ + " ", 1, 1));
    channel(i) = str2double(ch);
    platten(i) = upper(extractBetween(plt + " ", 1, 1));
    local_id(i) = str2double(pos);
    orientation(i) = str2num(char(ori)); %#ok<ST2NM>
end

activeMeta = table(serial, type, channel, platten, local_id, orientation, ...
    'VariableNames', {'serial','type','channel','platten','local_id','orientation'});

activeMeta = dropInvalidMetaRows(activeMeta, "active");

end

%% =========================================================================
function passiveMeta = parsePassiveTransducersFromJson(jsonHeader)

passiveList = getAnyPath(jsonHeader, ...
    {'PassiveAcousticInfos.ArraySensorPositions', ...
     'Passive acoustic infos.Array sensor positions'}, []);

if isempty(passiveList)
    passiveList = getAnyPath(jsonHeader, ...
        {'ContinuousAcquisition.ArraySensorPositions', ...
         'Continuous acquisition.Array sensor positions', ...
         'ContinuousAcquisition.ArraySensorPosition', ...
         'Continuous acquisition.Array sensor position'}, []);
end

passiveMeta = makeEmptyTransducerMetaTable();

if isempty(passiveList)
    return
end

hasSN = arrayfun(@(s) ~isempty(getAny(s, {'PiezoSN','Piezo SN','Piezo_SN','SensorSN','Sensor SN'}, '')), passiveList);
filtered = passiveList(hasSN);

if isempty(filtered)
    return
end

nP = numel(filtered);

serial = zeros(nP,1);
type = repmat("R", nP, 1);
channel = zeros(nP,1);
platten = strings(nP,1);
local_id = zeros(nP,1);
orientation = zeros(nP,1);

for i = 1:nP
    t = filtered(i);

    sn = strtrim(string(getAny(t, {'PiezoSN','Piezo SN','Piezo_SN','SensorSN','Sensor SN'}, 'NaN')));
    ch = strtrim(string(getAny(t, {'Channel'}, 'NaN')));
    plt = string(getAny(t, {'Platten','Platen'}, ''));
    pos = strtrim(string(getAny(t, {'Position'}, 'NaN')));
    ori = string(getAny(t, {'Orientation'}, '0'));

    serial(i) = str2double(sn);
    channel(i) = str2double(ch);
    platten(i) = upper(extractBetween(plt + " ", 1, 1));
    local_id(i) = str2double(pos);
    orientation(i) = str2num(char(ori)); %#ok<ST2NM>
end

passiveMeta = table(serial, type, channel, platten, local_id, orientation, ...
    'VariableNames', {'serial','type','channel','platten','local_id','orientation'});

passiveMeta = dropInvalidMetaRows(passiveMeta, "passive");

end

%% =========================================================================
function metaTbl = makeEmptyTransducerMetaTable()

metaTbl = table('Size', [0 6], ...
    'VariableTypes', {'double','string','double','string','double','double'}, ...
    'VariableNames', {'serial','type','channel','platten','local_id','orientation'});

end

%% =========================================================================
function metaTbl = dropInvalidMetaRows(metaTbl, labelText)

isBad = isnan(metaTbl.serial) | isnan(metaTbl.channel) | isnan(metaTbl.local_id) | ...
        metaTbl.platten == "" | metaTbl.type == "";

if any(isBad)
    warning("load_header:Invalid%sMeta", upperFirst(labelText), ...
        "Dropped %d invalid %s transducer row(s) from JSON metadata.", nnz(isBad), labelText);
    metaTbl(isBad,:) = [];
end

end

%% =========================================================================
function myPlattens = buildLegacyPlattens(plattenMeta, myBlock)

if isempty(plattenMeta)
    myPlattens = Platten.empty(0, 1);
    return
end

nP = height(plattenMeta);
myPlattens = Platten.empty(nP, 0);

for i = 1:nP
    myPlattens(i) = Platten(char(plattenMeta.ID(i)), char(plattenMeta.Face(i)), myBlock);
end

end

%% =========================================================================
function sensorGeometry = buildSensorGeometryTable(localPositionsFile, plattenLocationsFile, myBlock)

localTbl = loadSensorHolesFromExcel(localPositionsFile);

poseTbl = readtable(plattenLocationsFile, "PreserveVariableNames", true);
poseTbl = standardizePlattenPoseTable(poseTbl);

globalTbl = computeGlobalCoordinatesRect(localTbl, poseTbl, myBlock.sizes);

sensorGeometry = outerjoin( ...
    localTbl, ...
    globalTbl, ...
    'Keys', {'Platten','ID'}, ...
    'MergeKeys', true, ...
    'Type', 'left');

sensorGeometry = sortrows(sensorGeometry, {'Platten','ID'});

end

%% =========================================================================
function myPlattens = buildPlattensFromGeometry(sensorGeometry, myBlock)

if isempty(sensorGeometry)
    myPlattens = Platten.empty(0, 1);
    return
end

plattenIds = unique(sensorGeometry.Platten, "stable");
nP = numel(plattenIds);
myPlattens = Platten.empty(nP, 0);

for i = 1:nP
    thisId = plattenIds(i);
    rows = sensorGeometry(sensorGeometry.Platten == thisId, :);

    rows = sortrows(rows, "ID");

    faces = unique(rows.Face);
    faces = faces(~ismissing(faces) & faces ~= "");
    if numel(faces) ~= 1
        error("load_header:InvalidPlattenFace", ...
            "Expected exactly one face for platten %s, found %d.", thisId, numel(faces));
    end

    myPlattens(i) = Platten( ...
        char(thisId), ...
        char(faces(1)), ...
        myBlock, ...
        "holeIds", rows.ID, ...
        "xyHoles", [rows.x, rows.y], ...
        "type", "custom");
end

end

%% =========================================================================
function xyzPosition = mapTransducersToXYZ(metaTbl, sensorGeometry, labelText)

if isempty(metaTbl)
    xyzPosition = zeros(0,3);
    return
end

leftKey = string(metaTbl.platten) + "_" + string(metaTbl.local_id);
rightKey = string(sensorGeometry.Platten) + "_" + string(sensorGeometry.ID);

[isFound, loc] = ismember(leftKey, rightKey);

if any(~isFound)
    missingRows = metaTbl(~isFound, :);
    missingKeys = string(missingRows.platten) + "_" + string(missingRows.local_id);

    error("load_header:Missing%sGeometry", upperFirst(labelText), ...
        "Could not map %d %s transducer(s) to the Excel geometry table. Missing keys: %s", ...
        nnz(~isFound), labelText, strjoin(unique(missingKeys), ", "));
end

xyzPosition = [ ...
    sensorGeometry.X(loc), ...
    sensorGeometry.Y(loc), ...
    sensorGeometry.Z(loc)];

end

%% =========================================================================
function T = buildTransducersFromMeta(metaTbl, varargin)

if isempty(metaTbl)
    T = Transducers.empty(0, 1);
    return
end

typeChar = char(metaTbl.type);
plattenChar = char(metaTbl.platten);

T = Transducers( ...
    metaTbl.serial, ...
    typeChar(:,1), ...
    metaTbl.channel, ...
    plattenChar(:,1), ...
    metaTbl.local_id, ...
    metaTbl.orientation, ...
    varargin{:});

end

%% =========================================================================
function sensorsGlobal = computeGlobalCoordinatesRect(sensorsTbl, posesTbl, blockSizes)

reqS = ["Platten","ID","x","y"];
reqP = ["Platten","Face","Rotation","dx","dy"];

assert(all(ismember(reqS, string(sensorsTbl.Properties.VariableNames))), ...
    "sensorsTbl must contain variables: %s", strjoin(reqS, ", "));
assert(all(ismember(reqP, string(posesTbl.Properties.VariableNames))), ...
    "posesTbl must contain variables: %s", strjoin(reqP, ", "));

validateattributes(blockSizes, {'numeric'}, {'vector','numel',3,'real','finite','positive'}, ...
    mfilename, 'blockSizes');

LE = blockSizes(1);
LN = blockSizes(2);
LT = blockSizes(3);

sensorsTbl.Platten = string(sensorsTbl.Platten);
posesTbl.Platten   = string(posesTbl.Platten);
posesTbl.Face      = upper(strtrim(string(posesTbl.Face)));

sensorsTbl.ID = makeNumericColumn(sensorsTbl.ID, "ID", "sensorsTbl");
sensorsTbl.x  = makeNumericColumn(sensorsTbl.x,  "x",  "sensorsTbl");
sensorsTbl.y  = makeNumericColumn(sensorsTbl.y,  "y",  "sensorsTbl");

posesTbl.Rotation = makeNumericColumn(posesTbl.Rotation, "Rotation", "posesTbl");
posesTbl.dx       = makeNumericColumn(posesTbl.dx,       "dx",       "posesTbl");
posesTbl.dy       = makeNumericColumn(posesTbl.dy,       "dy",       "posesTbl");

% Excel geometry is provided in millimetres, while the block geometry is
% stored in metres. Convert local coordinates and platten offsets here so
% all downstream global coordinates are built consistently in metres.
sensorsTbl.x = sensorsTbl.x * 1e-3;
sensorsTbl.y = sensorsTbl.y * 1e-3;
posesTbl.dx = posesTbl.dx * 1e-3;
posesTbl.dy = posesTbl.dy * 1e-3;

sensorsTbl.rowIdx = (1:height(sensorsTbl)).';

joined = innerjoin(sensorsTbl, posesTbl, "Keys", "Platten");

missingPlattens = setdiff(unique(sensorsTbl.Platten), unique(posesTbl.Platten));
if ~isempty(missingPlattens)
    warning("computeGlobalCoordinatesRect:MissingPose", ...
        "No pose found for plattens: %s. Their sensors were skipped.", ...
        strjoin(missingPlattens, ", "));
end

alpha = deg2rad(joined.Rotation(:));
z = complex(joined.x(:) + joined.dx(:), joined.y(:) + joined.dy(:));
zr = z .* exp(1i * alpha);

x_face = real(zr);
y_face = imag(zr);

F = upper(joined.Face(:));
n = height(joined);

X = zeros(n,1);
Y = zeros(n,1);
Z = zeros(n,1);

idx = F == "N";
X(idx) = LE/2 - x_face(idx);
Y(idx) = LN;
Z(idx) = LT/2 + y_face(idx);

idx = F == "S";
X(idx) = LE/2 + x_face(idx);
Y(idx) = 0;
Z(idx) = LT/2 + y_face(idx);

idx = F == "E";
X(idx) = LE;
Y(idx) = LN/2 + x_face(idx);
Z(idx) = LT/2 + y_face(idx);

idx = F == "W";
X(idx) = 0;
Y(idx) = LN/2 - x_face(idx);
Z(idx) = LT/2 + y_face(idx);

idx = F == "T";
X(idx) = LE/2 + x_face(idx);
Y(idx) = LN/2 + y_face(idx);
Z(idx) = LT;

idx = F == "B";
X(idx) = LE/2 - x_face(idx);
Y(idx) = LN/2 + y_face(idx);
Z(idx) = 0;

unknown = ~(F == "N" | F == "S" | F == "E" | F == "W" | F == "T" | F == "B");
if any(unknown)
    bad = unique(F(unknown));
    error("computeGlobalCoordinatesRect:UnknownFace", ...
        "Unknown Face code(s): %s. Expected one of N,S,E,W,T,B.", ...
        strjoin(bad, ", "));
end

sensorsGlobal = table( ...
    joined.Platten(:), ...
    joined.ID(:), ...
    F(:), ...
    X(:), ...
    Y(:), ...
    Z(:), ...
    'VariableNames', {'Platten','ID','Face','X','Y','Z'});

sensorsGlobal.rowIdx = joined.rowIdx(:);
sensorsGlobal = sortrows(sensorsGlobal, "rowIdx");
sensorsGlobal.rowIdx = [];

end

%% =========================================================================
function sensorHoles = loadSensorHolesFromExcel(xlsxPath)

arguments
    xlsxPath (1,1) string
end

if ~isfile(xlsxPath)
    error("File not found: %s", xlsxPath);
end

sheets = sheetnames(xlsxPath);
if isempty(sheets)
    error("No sheets found in: %s", xlsxPath);
end

required = ["ID","x","y"];

sensorHoles = table('Size', [0 4], ...
    'VariableTypes', {'string','double','double','double'}, ...
    'VariableNames', {'Platten','ID','x','y'});

for iSheet = 1:numel(sheets)
    sh = string(sheets(iSheet));

    opts = detectImportOptions(xlsxPath, "Sheet", sh, ...
        "PreserveVariableNames", true);

    vnames = string(opts.VariableNames);
    map = strings(size(required));

    for k = 1:numel(required)
        hit = find(strcmpi(vnames, required(k)), 1, "first");
        if ~isempty(hit)
            map(k) = vnames(hit);
        end
    end

    if any(map == "")
        missing = strjoin(required(map == ""), ", ");
        error('Sheet "%s" is missing required column(s): %s', sh, missing);
    end

    opts.SelectedVariableNames = cellstr(map);
    T = readtable(xlsxPath, opts, "Sheet", sh);

    if isempty(T) || height(T) == 0
        continue
    end

    T = renamevars(T, cellstr(map), cellstr(required));

    T.ID = makeNumericColumn(T.ID, "ID", sh);
    T.x  = makeNumericColumn(T.x,  "x",  sh);
    T.y  = makeNumericColumn(T.y,  "y",  sh);

    T.Platten = repmat(sh, height(T), 1);
    T = movevars(T, "Platten", "Before", 1);

    sensorHoles = [sensorHoles; T]; %#ok<AGROW>
end

end

%% =========================================================================
function posesTbl = standardizePlattenPoseTable(posesTbl)

required = ["Platten","Face","Rotation","dx","dy"];
vnames = string(posesTbl.Properties.VariableNames);

map = strings(size(required));
for k = 1:numel(required)
    hit = find(strcmpi(vnames, required(k)), 1, "first");
    if ~isempty(hit)
        map(k) = vnames(hit);
    end
end

if any(map == "")
    missing = strjoin(required(map == ""), ", ");
    error("platten_locations.xlsx is missing required column(s): %s", missing);
end

posesTbl = renamevars(posesTbl, cellstr(map), cellstr(required));
posesTbl = posesTbl(:, cellstr(required));

posesTbl.Platten  = string(posesTbl.Platten);
posesTbl.Face     = upper(strtrim(string(posesTbl.Face)));
posesTbl.Rotation = makeNumericColumn(posesTbl.Rotation, "Rotation", "platten_locations.xlsx");
posesTbl.dx       = makeNumericColumn(posesTbl.dx,       "dx",       "platten_locations.xlsx");
posesTbl.dy       = makeNumericColumn(posesTbl.dy,       "dy",       "platten_locations.xlsx");

if any(ismissing(posesTbl.Platten) | posesTbl.Platten == "")
    error("Column Platten in platten_locations.xlsx contains empty values.");
end

if any(ismissing(posesTbl.Face) | posesTbl.Face == "")
    error("Column Face in platten_locations.xlsx contains empty values.");
end

if numel(unique(posesTbl.Platten)) ~= height(posesTbl)
    dup = unique(posesTbl.Platten(isDuplicatedString(posesTbl.Platten)));
    error("Each platten must appear only once in platten_locations.xlsx. Duplicates: %s", ...
        strjoin(dup, ", "));
end

end

%% =========================================================================
function x = makeNumericColumn(x, varName, sourceName)

if isnumeric(x)
    x = double(x);
    return
end

if iscell(x)
    x = string(x);
end

if ischar(x)
    x = string(cellstr(x));
end

if isstring(x) || iscategorical(x)
    x = str2double(string(x));
else
    error("Column %s in %s cannot be converted to numeric.", varName, sourceName);
end

if any(isnan(x))
    error("Column %s in %s contains non-numeric values.", varName, sourceName);
end

x = double(x);

end

%% =========================================================================
function tf = isDuplicatedString(s)

s = string(s);
[~, firstIdx] = unique(s, "stable");
tf = true(size(s));
tf(firstIdx) = false;

end

%% =========================================================================
function out = getAnyPath(s, pathList, defaultValue)

out = defaultValue;

for i = 1:numel(pathList)
    candidate = getFieldByPath(s, pathList{i});
    if ~isempty(candidate)
        out = candidate;
        return
    end
end

end

%% =========================================================================
function out = getAnyPathNum(s, pathList, defaultValue)

out = getAnyPath(s, pathList, defaultValue);

if isempty(out) || (ischar(out) && isempty(strtrim(out)))
    out = defaultValue;
    return
end

if ischar(out) || isstring(out)
    out = str2double(string(out));
end

if ~isnumeric(out) || isempty(out) || isnan(out)
    out = defaultValue;
end

end

%% =========================================================================
function out = getAny(s, fieldCandidates, defaultValue)

out = defaultValue;

if ~isstruct(s)
    return
end

f = fieldnames(s);
fValid = matlab.lang.makeValidName(f);

for i = 1:numel(fieldCandidates)
    target = matlab.lang.makeValidName(fieldCandidates{i});
    hit = find(strcmp(fValid, target), 1, "first");
    if ~isempty(hit)
        out = s.(f{hit});
        return
    end
end

end

%% =========================================================================
function out = getFieldByPath(s, pathStr)

out = [];

if ~isstruct(s)
    return
end

parts = split(string(pathStr), ".");
current = s;

for i = 1:numel(parts)
    if ~isstruct(current)
        out = [];
        return
    end

    f = fieldnames(current);
    fValid = matlab.lang.makeValidName(f);
    target = matlab.lang.makeValidName(parts(i));

    hit = find(strcmp(fValid, target), 1, "first");
    if isempty(hit)
        out = [];
        return
    end

    current = current.(f{hit});
end

out = current;

end

%% =========================================================================
function x_m = fallbackMmToM(x_mm, default_mm)

if isempty(x_mm) || ~isnumeric(x_mm) || isnan(x_mm)
    x_mm = default_mm;
end

x_m = double(x_mm) * 1e-3;

end

%% =========================================================================
function s = upperFirst(s)

s = string(s);
if strlength(s) == 0
    s = "";
else
    s = upper(extractBetween(s,1,1)) + extractAfter(s,1);
end

end
