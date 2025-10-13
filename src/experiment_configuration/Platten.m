classdef Platten
    % description:
    % A class for the definition of platten and their position during an experiment
    % This class defines the platten object, that includes info on the
    % physical platten and hole positions as well as how the platten is
    % used in the global context of the reaction frame
    
    properties
        type char       % cross or grid
        id(1,1) char    % id of the platten
        xy_holes(:,2) double     % positions of the transducer holes in local coordinates
        face(1,1) char % WHAT IS IT
        
        ep_x double % vector coordinates defining local e_x in the global block system of coordinates
        ep_y double % vector coordinates defining local e_y in the global block system of coordinates
        ep_z double % outward normal in the global block system of coordinates (pointing out of the block)
        offset % WHAT IS IT
    end
    
    properties (Dependent)
        n_holes % number of holes in platten
        R % rotation matrix from local to global coord system
    end
    
    methods

        %%% Constructor
        function obj = Platten(ID,face,block_data,holes_pos) % ,varargin

            obj.id = ID; % platten id
            if ismember(face,{'N','S','E','W','T','B'})
                obj.face = face;
            else
                disp('Wrong sample face for platten')
            end

            % Local positions of the holes
            obj.xy_holes = holes_pos;

            switch (obj.face)
                case 'N'
                    obj.ep_z = [0,1,0];
                    obj.ep_x = [-1,0,0];
                    obj.ep_y = [0,0,1]; % local coord vect in global coord system
                    obj.offset = [block_data.sizes(1)/2., block_data.sizes(2),...
                        block_data.sizes(3)/2.];
                    
                case 'S'
                    
                    obj.ep_z = [0,-1,0];
                    obj.ep_x=[1,0,0];
                    obj.ep_y=[0,0,1];
                    obj.offset = [block_data.sizes(1)/2.,0., block_data.sizes(3)/2.];
                    
                case 'E'
                    
                    obj.ep_z = [1,0,0];
                    obj.ep_x=[0,1,0];
                    obj.ep_y=[0,0,1];
                    
                    obj.offset = [block_data.sizes(1) ,block_data.sizes(2)/2.,...
                        block_data.sizes(3)/2.];
                    
                case 'W'
                    obj.ep_z = [-1,0,0];
                    obj.ep_x = [0,-1,0];
                    obj.ep_y = [0,0,1];
                    obj.offset = [0. ,block_data.sizes(2)/2., block_data.sizes(3)/2.];
                    
                case 'T'
                    obj.ep_z = [0,0,1];
                    obj.ep_x = [1,0,0];
                    obj.ep_y = [0,1,0];
                    obj.offset = [block_data.sizes(1)/2. ,block_data.sizes(2)/2.,...
                        block_data.sizes(3)];
                    
                case 'B'
                    obj.ep_z = [0,0,-1];
                    obj.ep_x = [-1,0,0];
                    obj.ep_y = [0,1,0];
                    obj.offset = [block_data.sizes(1)/2. ,block_data.sizes(2)/2.,...
                        0.];
            end
            
        end
        
        % Dependent properties

        % Get number of holes
        function value = get.n_holes(obj)
            value = length(obj.xy_holes);
        end
        
        % Get the rotation matrix
        function value = get.R(obj)
            % create rotation
            value = [obj.ep_x',obj.ep_y',obj.ep_z'];
        end

        %%% Instance methods

        % plot platten geometry in 2D
        function fig_handle = plattenplot2D(obj,varargin)
            % open figure from passed handle if it exists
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
            plot(obj.xy_holes(:,1),obj.xy_holes(:,2),'ok')
            hold on
            % add hole numbering
            holetxt = cellstr(num2str((0:(obj.n_holes-1))'));
            txtoffset = 2;
            text(obj.xy_holes(:,1)+txtoffset,obj.xy_holes(:,2),holetxt)
            
            % add edges of platten
            plot([-0.125 -0.125],[-0.125 0.125],'k')
            plot([-0.125 0.125],[0.125 0.125],'k')
            plot([0.125 0.125],[-0.125 0.125],'k')
            plot([-0.125 0.125],[-0.125 -0.125],'k')
            axis equal tight
            
            % axes labeling
            xlabel('Easting (m)')
            ylabel('Northing (m)')
            zlabel('Height (m)')
        end
        
        % plot platten geometry in 3D 
        function fig_handle = plattenplot3D(obj,block_data,varargin)
            % compute 3D locations
            xyz_loc = (obj.R*[obj.xy_holes(:,1), obj.xy_holes(:,2),...
                zeros(size(obj.xy_holes(:,1)))]')'+obj.offset;
            
            % open figure from passed handle if it exists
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
            % plot location of transducer holes for platten object
            plot3(xyz_loc(:,1),xyz_loc(:,2),xyz_loc(:,3),'ok')
            % add hole numbering
            holetxt = cellstr(num2str((0:(obj.n_holes-1))'));
            %txtoffset = 2;
            text(xyz_loc(:,1),xyz_loc(:,2),xyz_loc(:,3),holetxt)
            % add block edges ---- this will be dublicated plenty of times
            % ;(
            plot_cuboid(block_data.sizes,[0 0 0],fig_handle)
            axis equal tight
            % add platten letter ID in top-left corner of outer platten
            % face (as is physically stamped)
            letterIDpos = (obj.R*[-0.1 0.1 0]')'+obj.offset;
            text(letterIDpos(1),letterIDpos(2),letterIDpos(3),obj.id)
        end
        
        % plot platten geometry in 2D for one face of the block 
        function fig_handle = plattenplot2Dside(obj,sidemarker,varargin)
            % compute 3D locations
            xyz_loc = (obj.R*[obj.xy_holes(:,1), obj.xy_holes(:,2),...
                zeros(size(obj.xy_holes(:,1)))]')'+obj.offset;
            
            % get hole numbering
            holetxt = cellstr(num2str((0:(obj.n_holes-1))'));
            
            % open figure from passed handle if it exists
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
            % plot location of transducer holes for platten object
            switch sidemarker
                case 'N'
                    i=1;
                    j=3;
                case 'S'
                    i=1;
                    j=3;
                case 'E'
                    i=2;
                    j=3;
                case 'W'
                    i=2;
                    j=3;
                case 'T'
                    i=1;
                    j=2;
                case 'B'
                    i=1;
                    j=2;
                otherwise
                    disp('Wrong input for side indicator')
                    return;
            end
            plot(xyz_loc(:,i),xyz_loc(:,j),'ok')
            
            %text(xyz_loc(:,i),xyz_loc(:,j),holetxt)
            
            % add platten letter ID in top-left corner of outer platten
            % face (as is physically stamped)
            %letterIDpos = [0.24,0.24]';
            %text(letterIDpos(1),letterIDpos(2),obj.id)
        end
        
    end
    
end

