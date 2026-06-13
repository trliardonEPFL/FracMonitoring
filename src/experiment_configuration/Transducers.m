classdef Transducers
    % Transducers
    %
    % This class encapsulates all data of an array of transducers:
    % - serial #
    % - transducer type: Source or Receiver
    % - channel id
    % - platten id
    % - local hole id
    % - orientation
    % - optional stored xyz coordinates

    properties
        serial(:,1) int32 = int32.empty(0,1)
        type(:,1) char = char.empty(0,1)
        channel(:,1) int32 = int32.empty(0,1)
        platten(:,1) char = char.empty(0,1)
        local_id(:,1) int32 = int32.empty(0,1)
        orientation(:,1) double = zeros(0,1)
        wave_mode = false(0,1)
        xyz_position(:,3) double = zeros(0,3)
    end

    properties (Dependent)
        n_transducers
        n_sources
        n_receivers
    end

    methods

        %%% Constructor
        function obj = Transducers(serial, type, channel, platten, loc_id, orient, varargin)
            if nargin == 0
                return
            end

            p = inputParser;
            p.FunctionName = 'Transducers';
            addParameter(p, 'xyzPosition', [], @(x) isnumeric(x) && (isempty(x) || size(x,2) == 3));
            parse(p, varargin{:});

            xyzPosition = p.Results.xyzPosition;

            serial = int32(serial(:));
            type = char(type(:));
            channel = int32(channel(:));
            platten = char(platten(:));
            loc_id = int32(loc_id(:));
            orient = double(orient(:));

            n = numel(serial);
            if ~isequal(n, numel(type), numel(channel), numel(platten), numel(loc_id), numel(orient))
                error('Transducers:SizeMismatch', ...
                    'Properties should all have the same length.');
            end

            if ~isempty(xyzPosition) && size(xyzPosition,1) ~= n
                error('Transducers:XYZSizeMismatch', ...
                    '"xyzPosition" must have the same number of rows as the transducer arrays.');
            end

            [~, iaux] = sort(type);
            nr = sum(type == 'R');
            ns = numel(type) - nr;
            iaux_s = iaux(nr+1:nr+ns);
            iaux_r = iaux(1:nr);

            [~, is] = sort(channel(iaux_s));
            [~, ir] = sort(channel(iaux_r));

            re_order = [iaux_s(is); iaux_r(ir)];

            if numel(unique(channel(iaux_s))) ~= ns
                error('Transducers:DuplicateSourceChannel', ...
                    'Duplicate source channel detected.');
            end

            if numel(unique(channel(iaux_r))) ~= nr
                error('Transducers:DuplicateReceiverChannel', ...
                    'Duplicate receiver channel detected.');
            end

            obj.channel = channel(re_order);
            obj.serial = serial(re_order);
            obj.type = type(re_order);
            obj.platten = platten(re_order);
            obj.orientation = orient(re_order);
            obj.local_id = loc_id(re_order);
            obj.wave_mode = (obj.orientation ~= 0);

            if ~isempty(xyzPosition)
                obj.xyz_position = double(xyzPosition(re_order, :));
            end
        end

        %%% Methods for dependent properties

        function val = get.n_transducers(obj)
            val = length(obj.serial);
        end

        function val = get.n_sources(obj)
            val = length(find(obj.type == 'S'));
        end

        function val = get.n_receivers(obj)
            val = length(find(obj.type == 'R'));
        end

        %%% Instance methods

        function tf = hasStoredXYZ(obj)
            tf = ~isempty(obj.xyz_position) && size(obj.xyz_position,1) == obj.n_transducers;
        end

        function obj = setXYZPosition(obj, xyzPosition)
            if ~isnumeric(xyzPosition) || size(xyzPosition,2) ~= 3
                error('Transducers:InvalidXYZ', ...
                    '"xyzPosition" must be an n-by-3 numeric array.');
            end

            if size(xyzPosition,1) ~= obj.n_transducers
                error('Transducers:XYZSizeMismatch', ...
                    '"xyzPosition" must have %d rows.', obj.n_transducers);
            end

            obj.xyz_position = double(xyzPosition);
        end

        % calculate global coordinates (in block reference) of each transducer
        function xyzTransd = calc_global_coord(obj, platten_list)
            if obj.hasStoredXYZ()
                xyzTransd = obj.xyz_position;
                return
            end

            if nargin < 2 || isempty(platten_list)
                error('Transducers:MissingGeometry', ...
                    ['No stored xyz_position is available, and no platten list was ', ...
                     'provided for fallback coordinate reconstruction.']);
            end

            xyzTransd = zeros(obj.n_transducers, 3);

            for ii = 1:obj.n_transducers
                p = [];
                for ip = 1:length(platten_list)
                    currentPlatten = getPlattenAt(platten_list, ip);
                    if strcmp(obj.platten(ii), currentPlatten.id)
                        p = currentPlatten;
                        break
                    end
                end

                if isempty(p)
                    disp('transducers location NOT found !! - inconsistent data');
                    xyzTransd(ii,:) = [-999., -999., -999.];
                    continue
                end

                if ismethod(p, 'getHoleXY')
                    xyloc = p.getHoleXY(double(obj.local_id(ii)));
                else
                    xyloc = p.xy_holes(obj.local_id(ii)+1, :);
                end

                x_l = xyloc(1);
                y_l = xyloc(2);
                z_l = 0.;
                xyzTransd(ii,:) = (p.R * [x_l; y_l; z_l])' + p.offset;
            end
        end

        % method returning the transducers channel of transducers
        % located in a given platten either source or receiver
        function channels_on_platten = Transducers_on_platten(obj, platten_char, s_r_char)

            pl_obj = unique(obj.platten);

            if isempty(intersect(platten_char, pl_obj))
                disp('The letter of the platten given is not in the transducer objet ! error ');
                return
            end

            kc = find(obj.platten == platten_char);

            if (s_r_char ~= 'S') && (s_r_char ~= 'R')
                disp('The letter given for source or receiver is neither S or R ! error ');
                return
            end

            if (s_r_char == 'S')
                channels_on_platten = kc(obj.type(kc) == s_r_char);
            else
                channels_on_platten = kc(obj.type(kc) == s_r_char) - obj.n_sources;
            end
        end

        % 3D plot of the transducer locations
        function fig_handle = transducerplot3D(obj, platten_list, varargin)
            narg = length(varargin);

            if ~isempty(varargin) && ~isempty(varargin{1}) && isgraphics(varargin{1})
                fig_handle = figure(varargin{1});
            else
                fig_handle = figure;
                axis square
                xlabel('Easting (m)')
                ylabel('Northing (m)')
                zlabel('Height (m)')
            end
            hold on

            xyzTransd = calc_global_coord(obj, platten_list);
            plotstyleS = 'ro';
            plotstyleR = 'bo';
            if narg >= 2
                if ~isempty(varargin{2}) && ischar(varargin{2})
                    plotstyleS = varargin{2};
                    plotstyleR = varargin{2};
                end
            end

            mkrsize = 10;
            plot3(xyzTransd(1:obj.n_sources,1), xyzTransd(1:obj.n_sources,2), ...
                xyzTransd(1:obj.n_sources,3), plotstyleS, 'MarkerSize', mkrsize);
            plot3(xyzTransd(obj.n_sources+1:end,1), xyzTransd(obj.n_sources+1:end,2), ...
                xyzTransd(obj.n_sources+1:end,3), plotstyleR, 'MarkerSize', mkrsize);
            plot3(xyzTransd(obj.wave_mode==1,1), xyzTransd(obj.wave_mode==1,2), ...
                xyzTransd(obj.wave_mode==1,3), '.k')

            if narg >= 3
                if ~isempty(varargin{3}) && isnumeric(varargin{3})
                    offset = 0.004;
                    text(xyzTransd(:,1)+offset, xyzTransd(:,2)+offset, xyzTransd(:,3)+offset, ...
                        num2cell(obj.channel));
                end
            end
        end

        % 2D plot of the transducer locations for one face of the block
        function fig_handle = transducerplot2D(obj, arg1, arg2, varargin)
            if ischar(arg1) || (isstring(arg1) && isscalar(arg1))
                sidemarker = char(arg1);
                platten_list = arg2;
            else
                platten_list = arg1;
                sidemarker = char(arg2);
            end

            narg = length(varargin);

            if ~isempty(varargin) && ~isempty(varargin{1}) && isgraphics(varargin{1})
                fig_handle = figure(varargin{1});
            else
                fig_handle = figure;
            end
            hold on

            xyzTransd = calc_global_coord(obj, platten_list);
            plotstyleS = 'ro';
            plotstyleR = 'bo';
            if narg >= 2
                if ~isempty(varargin{2}) && ischar(varargin{2})
                    plotstyleS = varargin{2};
                    plotstyleR = varargin{2};
                end
            end
            mkrsize = 10;

            switch sidemarker
                case 'N'
                    i = 1;
                    j = 3;
                case 'S'
                    i = 1;
                    j = 3;
                case 'E'
                    i = 2;
                    j = 3;
                case 'W'
                    i = 2;
                    j = 3;
                case 'T'
                    i = 1;
                    j = 2;
                case 'B'
                    i = 1;
                    j = 2;
                otherwise
                    disp('Wrong input for side indicator')
                    return;
            end

            if narg >= 3
                if ~isempty(varargin{3}) && isnumeric(varargin{3})
                    offset = 0.004;
                    i_plattenid = [];
                    for i_platten = 1:length(platten_list)
                        currentPlatten = getPlattenAt(platten_list, i_platten);
                        if currentPlatten.face == sidemarker
                            i_plattenid = currentPlatten.id;
                        end
                    end
                    for i_transducer = 1:obj.n_transducers
                        if ~isempty(i_plattenid) && obj.platten(i_transducer) == i_plattenid
                            if i_transducer <= obj.n_sources
                                plotstyle = plotstyleS;
                            else
                                plotstyle = plotstyleR;
                            end
                            plot(xyzTransd(i_transducer,i), ...
                                xyzTransd(i_transducer,j), plotstyle, 'MarkerSize', mkrsize);

                            if obj.wave_mode(i_transducer) == 1
                                plot(xyzTransd(i_transducer,i), ...
                                    xyzTransd(i_transducer,j), '.k')
                            end

                            text(xyzTransd(i_transducer,i)+offset, ...
                                xyzTransd(i_transducer,j)+offset, ...
                                num2cell(obj.channel(i_transducer)));
                        end
                    end
                end
            end
        end

        function dists = transducerdists(obj, platten_list)
            xyzTransd = calc_global_coord(obj, platten_list);
            dx = xyzTransd(:,1) - xyzTransd(:,1)';
            dy = xyzTransd(:,2) - xyzTransd(:,2)';
            dz = xyzTransd(:,3) - xyzTransd(:,3)';
            dists = sqrt(dx.^2 + dy.^2 + dz.^2);
        end

        function directions = transducerdirections(obj, platten_list)
            xyzTransd = calc_global_coord(obj, platten_list);
            dx = xyzTransd(:,1) - xyzTransd(:,1)';
            dy = xyzTransd(:,2) - xyzTransd(:,2)';
            dz = xyzTransd(:,3) - xyzTransd(:,3)';
            d = sqrt(dx.^2 + dy.^2 + dz.^2);
            d(d == 0) = NaN;
            directions = cat(3, dx ./ d, dy ./ d, dz ./ d);
        end

        % Construct  S-R pairs object without the intra-platten pairs
        function objpair = AllexceptintraPairs(TransducerObj, platten_list)
            n_s = length(find(TransducerObj.type=='S'));
            n_r = length(find(TransducerObj.type=='R'));
            myMap = zeros((n_s*n_r),2);
            wave_type_mat = zeros((n_s*n_r),2);
            ch = linspace(1,n_r,n_r)';
            k = 1;
            for i = 1:n_s
                source_platten = TransducerObj.platten(i);
                R_on_platten = Transducers_on_platten(TransducerObj, source_platten, 'R');

                other_r = setdiff(ch, R_on_platten);

                myMap(k:k+length(other_r)-1,1) = i;
                myMap(k:k+length(other_r)-1,2) = other_r;
                wave_type_mat(k:k+length(other_r)-1,1) = TransducerObj.wave_mode(i);
                wave_type_mat(k:k+length(other_r)-1,2) = TransducerObj.wave_mode(other_r);

                k = k + length(other_r);
            end

            myMap = myMap(1:k-1,:);
            wave_type = [];

            for i = 1:k-1
                if (~wave_type_mat(i,1))
                    wt = 'P';
                else
                    wt = 'S';
                end

                if (~wave_type_mat(i,2))
                    wave_type = [wave_type ; char(strcat(wt,'P'))]; %#ok<AGROW>
                else
                    wave_type = [wave_type ; char(strcat(wt,'S'))]; %#ok<AGROW>
                end
            end

            objpair = SourceReceiverPairs(TransducerObj, platten_list, myMap, wave_type);
        end

        function objpair = TwoPlattenPairs(TransducerObj, platten_list, p_1, p_2)
            n_p = length(platten_list);

            pl_f = char(zeros(n_p,1));
            for p = 1:n_p
                currentPlatten = getPlattenAt(platten_list, p);
                pl_f(p) = currentPlatten.face;
            end

            if isempty(intersect(pl_f,p_1)) || isempty(intersect(pl_f,p_2))
                disp(' error in given platten face or corresponding platten list input!');
                return
            end

            p_first = find(pl_f==p_1);
            p_two = find(pl_f==p_2);

            platten_first = getPlattenAt(platten_list, p_first);
            platten_two = getPlattenAt(platten_list, p_two);

            ks_1 = find(((TransducerObj.platten==platten_first.id) .* (TransducerObj.type=='S'))==1);
            s_type = TransducerObj.wave_mode(ks_1);
            kr_2 = find(((TransducerObj.platten==platten_two.id) .* (TransducerObj.type=='R'))==1) - TransducerObj.n_sources;
            r_type = TransducerObj.wave_mode(kr_2);
            myMap = zeros((length(ks_1))*(length(kr_2)),2);
            wave_type_mat = zeros((length(ks_1))*(length(kr_2)),2);

            k = 1;
            for i = 1:length(ks_1)
                myMap(k:k+length(kr_2)-1,1) = ks_1(i);
                myMap(k:k+length(kr_2)-1,2) = kr_2;
                wave_type_mat(k:k+length(kr_2)-1,1) = s_type(i);
                wave_type_mat(k:k+length(kr_2)-1,2) = r_type;
                k = k + length(kr_2);
            end

            myMap = myMap(1:k-1,:);
            wave_type = [];

            for i = 1:k-1
                if (~wave_type_mat(i,1))
                    wt = 'P';
                else
                    wt = 'S';
                end

                if (~wave_type_mat(i,2))
                    wave_type = [wave_type ; char(strcat(wt,'P'))]; %#ok<AGROW>
                else
                    wave_type = [wave_type ; char(strcat(wt,'S'))]; %#ok<AGROW>
                end
            end

            objpair = SourceReceiverPairs(TransducerObj, platten_list, myMap, wave_type);
        end

        function objpair = SinglePlattenPairs(TransducerObj, platten_list, p_1, p_2, t_1, SRindicator)
            TwoplattenPairs = TwoPlattenPairs(TransducerObj, platten_list, p_1, p_2);
            if SRindicator == 'S'
                idx = find(TwoplattenPairs.SRmap(:,1) == t_1);
            elseif SRindicator == 'R'
                idx = find(TwoplattenPairs.SRmap(:,2) == t_1);
            else
                disp('Wrong input, only S or R is acceptable');
            end
            myMap = TwoplattenPairs.SRmap(idx,:);
            wave_type = TwoplattenPairs.wave_type(idx,:);

            objpair = SourceReceiverPairs(TransducerObj, platten_list, myMap, wave_type);
        end

        function objpair = AllPairsOppositePlattens(TransducerObj, platten_list)
            n_s = length(find(TransducerObj.type=='S'));
            n_r = length(find(TransducerObj.type=='R'));
            myMap = zeros((n_s*n_r),2);
            wave_type_mat = zeros((n_s*n_r),2);
            n_p = length(platten_list);
            pl_f = char(zeros(n_p,1));
            for p = 1:n_p
                currentPlatten = getPlattenAt(platten_list, p);
                pl_f(p) = currentPlatten.face;
            end

            k = 1;
            for p = 1:n_p
                currentPlatten = getPlattenAt(platten_list, p);

                switch currentPlatten.face
                    case 'B'
                        p_opp = find(pl_f=='T');
                    case 'T'
                        p_opp = find(pl_f=='B');
                    case 'E'
                        p_opp = find(pl_f=='W');
                    case 'W'
                        p_opp = find(pl_f=='E');
                    case 'N'
                        p_opp = find(pl_f=='S');
                    case 'S'
                        p_opp = find(pl_f=='N');
                    otherwise
                        disp('error in platten face and opposite- check your inputs')
                end

                oppPlatten = getPlattenAt(platten_list, p_opp);
                ks = find(((TransducerObj.platten==currentPlatten.id) .* (TransducerObj.type=='S'))==1);
                s_type = TransducerObj.wave_mode(ks);
                kr = find(((TransducerObj.platten==oppPlatten.id) .* (TransducerObj.type=='R'))==1) - TransducerObj.n_sources;
                r_type = TransducerObj.wave_mode(kr);
                for i = 1:length(ks)
                    myMap(k:k+length(kr)-1,1) = ks(i);
                    myMap(k:k+length(kr)-1,2) = kr;
                    wave_type_mat(k:k+length(kr)-1,1) = s_type(i);
                    wave_type_mat(k:k+length(kr)-1,2) = r_type;
                    k = k + length(kr);
                end
            end

            myMap = myMap(1:k-1,:);
            wave_type = [];

            for i = 1:k-1
                if (~wave_type_mat(i,1))
                    wt = 'P';
                else
                    wt = 'S';
                end

                if (~wave_type_mat(i,2))
                    wave_type = [wave_type ; char(strcat(wt,'P'))]; %#ok<AGROW>
                else
                    wave_type = [wave_type ; char(strcat(wt,'S'))]; %#ok<AGROW>
                end
            end

            objpair = SourceReceiverPairs(TransducerObj, platten_list, myMap, wave_type);
        end

        function objpair = TwoPlattenPairsAll(TransducerObj, platten_list, p_1, p_2)
            pair_1 = TwoPlattenPairs(TransducerObj, platten_list, p_1, p_2);
            pair_2 = TwoPlattenPairs(TransducerObj, platten_list, p_2, p_1);
            myMap = [pair_1.SRmap; pair_2.SRmap];
            wave_type = [pair_1.wave_type; pair_2.wave_type];
            objpair = SourceReceiverPairs(TransducerObj, platten_list, myMap, wave_type);
        end

        function objpair = OnePlattenPairsAll(TransducerObj, platten_list, p_1)
            objpair = TwoPlattenPairs(TransducerObj, platten_list, p_1, p_1);
        end

        function objpair = SidePlattenPairsAll(TransducerObj, platten_list, p_1)
            pair_1 = TwoPlattenPairsAll(TransducerObj, platten_list, p_1, 'T');
            pair_2 = TwoPlattenPairsAll(TransducerObj, platten_list, p_1, 'B');
            myMap = [pair_1.SRmap; pair_2.SRmap];
            wave_type = [pair_1.wave_type; pair_2.wave_type];
            objpair = SourceReceiverPairs(TransducerObj, platten_list, myMap, wave_type);
        end

        function objpair = AllPairsSamePlattens(TransducerObj, platten_list)
            n_sB = length(find((TransducerObj.type=='S').*(TransducerObj.platten=='A')));
            n_rB = length(find((TransducerObj.type=='R').*(TransducerObj.platten=='A')));
            n_sT = length(find((TransducerObj.type=='S').*(TransducerObj.platten=='B')));
            n_rT = length(find((TransducerObj.type=='R').*(TransducerObj.platten=='B')));
            myMap = zeros((n_sB*n_rB+n_sT*n_rT),2);
            wave_type_mat = zeros((n_sB*n_rB+n_sT*n_rT),2);

            pl_f = ['A';'B'];
            k = 1;
            for p = 1:2
                ks = find(((TransducerObj.platten==pl_f(p)) .* (TransducerObj.type=='S'))==1);
                s_type = TransducerObj.wave_mode(ks);
                kr = find(((TransducerObj.platten==pl_f(p)) .* (TransducerObj.type=='R'))==1) - TransducerObj.n_sources;
                r_type = TransducerObj.wave_mode(kr);
                for i = 1:length(ks)
                    myMap(k:k+length(kr)-1,1) = ks(i);
                    myMap(k:k+length(kr)-1,2) = kr;
                    wave_type_mat(k:k+length(kr)-1,1) = s_type(i);
                    wave_type_mat(k:k+length(kr)-1,2) = r_type;
                    k = k + length(kr);
                end
            end

            myMap = myMap(1:k-1,:);
            wave_type = [];

            for i = 1:k-1
                if (~wave_type_mat(i,1))
                    wt = 'P';
                else
                    wt = 'S';
                end

                if (~wave_type_mat(i,2))
                    wave_type = [wave_type ; char(strcat(wt,'P'))]; %#ok<AGROW>
                else
                    wave_type = [wave_type ; char(strcat(wt,'S'))]; %#ok<AGROW>
                end
            end

            objpair = SourceReceiverPairs(TransducerObj, platten_list, myMap, wave_type);
        end

        function objpair = SidePairsNeighborPlattens(TransducerObj, platten_list, sidemarker)
            n_p = length(platten_list);
            pl_f = char(zeros(n_p,1));
            for p = 1:n_p
                currentPlatten = getPlattenAt(platten_list, p);
                pl_f(p) = currentPlatten.face;
            end

            if isempty(intersect(pl_f,sidemarker))
                disp(' error in given platten face or corresponding platten list input!');
                return
            end

            p_side = find(pl_f==sidemarker);
            sidePlatten = getPlattenAt(platten_list, p_side);

            ks_1 = find(((TransducerObj.platten==sidePlatten.id) .* (TransducerObj.type=='S'))==1);
            kr_2 = find(((TransducerObj.platten==sidePlatten.id) .* (TransducerObj.type=='R'))==1) - TransducerObj.n_sources;

            switch sidemarker
                case 'N'
                    knb = 1:4;
                case 'S'
                    knb = 5:8;
                case 'E'
                    knb = 9:12;
                case 'W'
                    knb = 13:16;
                otherwise
                    disp(' error in given platten face or corresponding platten list input!')
            end
            ks_tb = zeros(length(knb),1);
            kr_tb = ks_tb;
            for ki = 1:length(knb)
                ks_tb(ki,1) = find(((TransducerObj.channel==knb(ki)-1) .* (TransducerObj.type=='S'))==1);
                kr_tb(ki,1) = find(((TransducerObj.channel==knb(ki)-1) .* (TransducerObj.type=='R'))==1) - TransducerObj.n_sources;
            end

            s_type = TransducerObj.wave_mode(ks_1);
            r_type = TransducerObj.wave_mode(kr_2);
            stb_type = TransducerObj.wave_mode(ks_tb);
            rtb_type = TransducerObj.wave_mode(kr_tb);

            myMap = zeros((length(ks_1))*(length(kr_tb))+(length(ks_tb))*(length(kr_2)),2);
            wave_type_mat = zeros((length(ks_1))*(length(kr_tb))+(length(ks_tb))*(length(kr_2)),2);

            k = 1;
            for i = 1:length(ks_1)
                myMap(k:k+length(kr_tb)-1,1) = ks_1(i);
                myMap(k:k+length(kr_tb)-1,2) = kr_tb;
                wave_type_mat(k:k+length(kr_tb)-1,1) = s_type(i);
                wave_type_mat(k:k+length(kr_tb)-1,2) = rtb_type;
                k = k + length(kr_tb);
            end

            for j = 1:length(ks_tb)
                myMap(k:k+length(kr_2)-1,1) = ks_tb(j);
                myMap(k:k+length(kr_2)-1,2) = kr_2;
                wave_type_mat(k:k+length(kr_2)-1,1) = stb_type(j);
                wave_type_mat(k:k+length(kr_2)-1,2) = r_type;
                k = k + length(kr_2);
            end

            myMap = myMap(1:k-1,:);
            wave_type = [];

            for i = 1:k-1
                if (~wave_type_mat(i,1))
                    wt = 'P';
                else
                    wt = 'S';
                end

                if (~wave_type_mat(i,2))
                    wave_type = [wave_type ; char(strcat(wt,'P'))]; %#ok<AGROW>
                else
                    wave_type = [wave_type ; char(strcat(wt,'S'))]; %#ok<AGROW>
                end
            end

            objpair = SourceReceiverPairs(TransducerObj, platten_list, myMap, wave_type);
        end

        function objpair = FacingPairs(TransducerObj, platten_list)
            ks = 1:32;
            s_type = TransducerObj.wave_mode(ks);
            wave_type = [];
            for i = 1:length(s_type)
                if s_type(i)
                    wave_type = [wave_type; char(strcat('S','S'))]; %#ok<AGROW>
                else
                    wave_type = [wave_type; char(strcat('P','P'))]; %#ok<AGROW>
                end
            end

            objpair = SourceReceiverPairs(TransducerObj, platten_list, [1:32;1:32]', wave_type);
        end

    end
end

function plattenObj = getPlattenAt(platten_list, idx)
if iscell(platten_list)
    plattenObj = platten_list{idx};
else
    plattenObj = platten_list(idx);
end
end
