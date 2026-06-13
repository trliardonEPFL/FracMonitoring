classdef Platten
    % Platten
    % ---------------------------------------------------------------------
    % A class defining a platten, its local hole map, and its mounted pose
    % on the specimen/block.
    %
    % Backward compatibility:
    %   obj = Platten(ID, face, blockData)
    %       -> uses legacy hardcoded hole geometry for known plattens
    %
    % Data-driven mode:
    %   obj = Platten(ID, face, blockData, ...
    %       "holeIds", holeIds, ...
    %       "xyHoles", xyHoles, ...
    %       "type", type)
    % ---------------------------------------------------------------------

    properties
        type char = ''
        id (1,1) char
        face (1,1) char

        hole_ids (:,1) double = zeros(0,1)
        xy_holes (:,2) double = zeros(0,2)

        ep_x (1,3) double = [1 0 0]
        ep_y (1,3) double = [0 1 0]
        ep_z (1,3) double = [0 0 1]
        offset (1,3) double = [0 0 0]
    end

    properties (Dependent)
        n_holes
        R
    end

    methods
        %% Constructor
        function obj = Platten(ID, face, blockData, varargin)

            if nargin == 0
                return
            end

            obj.id = char(ID);

            face = upper(char(face));
            if ismember(face, {'N','S','E','W','T','B'})
                obj.face = face;
            else
                error('Platten:InvalidFace', ...
                    'Invalid face "%s". Allowed faces are N, S, E, W, T, B.', face);
            end

            obj = setPoseFromFace(obj, blockData);

            p = inputParser;
            p.FunctionName = 'Platten';
            addParameter(p, 'holeIds', [], @(x) isnumeric(x) && isvector(x));
            addParameter(p, 'xyHoles', [], @(x) isnumeric(x) && (isempty(x) || size(x,2) == 2));
            addParameter(p, 'type', '', @(x) ischar(x) || isstring(x));
            addParameter(p, 'useLegacyGeometry', [], @(x) islogical(x) && isscalar(x));
            parse(p, varargin{:});

            holeIds = p.Results.holeIds;
            xyHoles = p.Results.xyHoles;
            typeIn = char(string(p.Results.type));

            hasHoleIds = ~isempty(holeIds);
            hasXyHoles = ~isempty(xyHoles);

            if xor(hasHoleIds, hasXyHoles)
                error('Platten:IncompleteHoleDefinition', ...
                    'Provide both "holeIds" and "xyHoles", or neither.');
            end

            useLegacyGeometry = p.Results.useLegacyGeometry;
            if isempty(useLegacyGeometry)
                useLegacyGeometry = ~(hasHoleIds && hasXyHoles);
            end

            if hasHoleIds && hasXyHoles
                holeIds = holeIds(:);
                if size(xyHoles,1) ~= numel(holeIds)
                    error('Platten:SizeMismatch', ...
                        '"holeIds" and "xyHoles" must have the same number of rows.');
                end

                if numel(unique(holeIds)) ~= numel(holeIds)
                    error('Platten:DuplicateHoleIds', ...
                        'Duplicate values found in "holeIds" for platten %s.', obj.id);
                end

                obj.hole_ids = double(holeIds);
                obj.xy_holes = double(xyHoles);

                if strlength(string(typeIn)) > 0
                    obj.type = typeIn;
                else
                    obj.type = 'custom';
                end
            elseif useLegacyGeometry
                [legacyType, legacyHoleIds, legacyXyHoles] = obj.buildLegacyGeometry(obj.id);
                obj.type = legacyType;
                obj.hole_ids = legacyHoleIds;
                obj.xy_holes = legacyXyHoles;
            else
                obj.type = 'custom';
                obj.hole_ids = zeros(0,1);
                obj.xy_holes = zeros(0,2);
            end
        end

        %% Dependent properties
        function value = get.n_holes(obj)
            value = size(obj.xy_holes, 1);
        end

        function value = get.R(obj)
            value = [obj.ep_x', obj.ep_y', obj.ep_z'];
        end

        %% Geometry access
        function xy = getHoleXY(obj, holeId)
            idx = find(obj.hole_ids == holeId, 1, 'first');
            if isempty(idx)
                error('Platten:HoleNotFound', ...
                    'Hole ID %g not found on platten %s.', holeId, obj.id);
            end
            xy = obj.xy_holes(idx, :);
        end

        function tf = hasHole(obj, holeId)
            tf = any(obj.hole_ids == holeId);
        end

        function xyz = getHoleXYZ(obj, holeId)
            xy = obj.getHoleXY(holeId);
            xyz = (obj.R * [xy(1); xy(2); 0])' + obj.offset;
        end

        %% Plot platten geometry in 2D
        function fig_handle = plattenplot2D(obj, varargin)
            if ~isempty(varargin)
                if isgraphics(varargin{1})
                    fig_handle = figure(varargin{1});
                    hold on
                else
                    fig_handle = figure;
                end
            else
                fig_handle = figure;
            end

            plot(obj.xy_holes(:,1), obj.xy_holes(:,2), 'ok')
            hold on

            holetxt = cellstr(num2str(obj.hole_ids));
            txtoffset = 2;
            text(obj.xy_holes(:,1) + txtoffset, obj.xy_holes(:,2), holetxt)

            plot([-0.125 -0.125], [-0.125 0.125], 'k')
            plot([-0.125 0.125], [0.125 0.125], 'k')
            plot([0.125 0.125], [-0.125 0.125], 'k')
            plot([-0.125 0.125], [-0.125 -0.125], 'k')
            axis equal tight

            xlabel('Easting (m)')
            ylabel('Northing (m)')
            zlabel('Height (m)')
        end

        %% Plot platten geometry in 3D
        function fig_handle = plattenplot3D(obj, blockData, varargin)
            xyz_loc = (obj.R * [obj.xy_holes(:,1), obj.xy_holes(:,2), ...
                zeros(size(obj.xy_holes,1),1)]')' + obj.offset;

            if ~isempty(varargin)
                if isgraphics(varargin{1})
                    fig_handle = figure(varargin{1});
                else
                    fig_handle = figure;
                end
            else
                fig_handle = figure;
            end
            hold on

            plot3(xyz_loc(:,1), xyz_loc(:,2), xyz_loc(:,3), 'ok')
            holetxt = cellstr(num2str(obj.hole_ids));
            text(xyz_loc(:,1), xyz_loc(:,2), xyz_loc(:,3), holetxt)

            plot_cuboid(blockData.sizes, [0 0 0], fig_handle)
            axis equal tight

            letterIDpos = (obj.R * [-0.1 0.1 0]')' + obj.offset;
            text(letterIDpos(1), letterIDpos(2), letterIDpos(3), obj.id)
        end

        %% Plot platten geometry in 2D for one face of the block
        function fig_handle = plattenplot2Dside(obj, sidemarker, varargin)
            xyz_loc = (obj.R * [obj.xy_holes(:,1), obj.xy_holes(:,2), ...
                zeros(size(obj.xy_holes,1),1)]')' + obj.offset;

            if ~isempty(varargin)
                if isgraphics(varargin{1})
                    fig_handle = figure(varargin{1});
                else
                    fig_handle = figure;
                end
            else
                fig_handle = figure;
            end
            hold on

            switch upper(char(sidemarker))
                case {'N','S'}
                    i = 1;
                    j = 3;
                case {'E','W'}
                    i = 2;
                    j = 3;
                case {'T','B'}
                    i = 1;
                    j = 2;
                otherwise
                    error('Platten:InvalidSideMarker', ...
                        'Invalid sidemarker "%s". Allowed values are N, S, E, W, T, B.', sidemarker);
            end

            plot(xyz_loc(:,i), xyz_loc(:,j), 'ok')
        end
    end

    methods (Access = private)
        function obj = setPoseFromFace(obj, blockData)
            switch obj.face
                case 'N'
                    obj.ep_z = [0, 1, 0];
                    obj.ep_x = [-1, 0, 0];
                    obj.ep_y = [0, 0, 1];
                    obj.offset = [blockData.sizes(1)/2, blockData.sizes(2), blockData.sizes(3)/2];

                case 'S'
                    obj.ep_z = [0, -1, 0];
                    obj.ep_x = [1, 0, 0];
                    obj.ep_y = [0, 0, 1];
                    obj.offset = [blockData.sizes(1)/2, 0, blockData.sizes(3)/2];

                case 'E'
                    obj.ep_z = [1, 0, 0];
                    obj.ep_x = [0, 1, 0];
                    obj.ep_y = [0, 0, 1];
                    obj.offset = [blockData.sizes(1), blockData.sizes(2)/2, blockData.sizes(3)/2];

                case 'W'
                    obj.ep_z = [-1, 0, 0];
                    obj.ep_x = [0, -1, 0];
                    obj.ep_y = [0, 0, 1];
                    obj.offset = [0, blockData.sizes(2)/2, blockData.sizes(3)/2];

                case 'T'
                    obj.ep_z = [0, 0, 1];
                    obj.ep_x = [1, 0, 0];
                    obj.ep_y = [0, 1, 0];
                    obj.offset = [blockData.sizes(1)/2, blockData.sizes(2)/2, blockData.sizes(3)];

                case 'B'
                    obj.ep_z = [0, 0, -1];
                    obj.ep_x = [-1, 0, 0];
                    obj.ep_y = [0, 1, 0];
                    obj.offset = [blockData.sizes(1)/2, blockData.sizes(2)/2, 0];
            end
        end
    end

    methods (Static, Access = private)
        function [type, holeIds, xyHoles] = buildLegacyGeometry(ID)
            switch ID
                case {'A','B'}
                    type = 'cross';

                    dcross = 18e-3;
                    ddiag1 = 34e-3;
                    ddiag2 = 28e-3;

                    x_tmp = [zeros(1,10), [5 4 3 2 1] * dcross, ...
                        -[1 2 3 4 5] * dcross, ...
                        [-(ddiag1 + 2*ddiag2), -(ddiag1 + ddiag2), -ddiag1, ...
                         ddiag1, ddiag1 + ddiag2, ddiag1 + 2*ddiag2, ...
                        -(ddiag1 + 2*ddiag2), -(ddiag1 + ddiag2), -ddiag1, ...
                         ddiag1, ddiag1 + ddiag2, ddiag1 + 2*ddiag2] / sqrt(2)]';

                    y_tmp = [[5 4 3 2 1] * dcross, -[1 2 3 4 5] * dcross, ...
                        zeros(1,10), ...
                        [(ddiag1 + 2*ddiag2), (ddiag1 + ddiag2), ddiag1, ...
                         ddiag1, ddiag1 + ddiag2, ddiag1 + 2*ddiag2, ...
                        -(ddiag1 + 2*ddiag2), -(ddiag1 + ddiag2), -ddiag1, ...
                         -ddiag1, -(ddiag1 + ddiag2), -(ddiag1 + 2*ddiag2)] / sqrt(2)]';

                    xyHoles = [x_tmp, y_tmp];
                    holeIds = (0:size(xyHoles,1)-1)';

                case {'C','D','E','F'}
                    type = 'grid';

                    dhoriz = 50e-3;
                    dvert1 = 20e-3;
                    dvert2 = 30e-3;

                    x_tmp = repmat([-dhoriz 0 dhoriz], 1, 4)';
                    y_tmp = [ones(1,3) * (dvert1 + dvert2), ones(1,3) * dvert1, ...
                        ones(1,3) * -dvert1, ones(1,3) * -(dvert1 + dvert2)]';

                    xyHoles = [x_tmp, y_tmp];
                    holeIds = (0:size(xyHoles,1)-1)';

                otherwise
                    error('Platten:UnknownLegacyGeometry', ...
                        'No legacy geometry is defined for platten %s.', ID);
            end
        end
    end
end
