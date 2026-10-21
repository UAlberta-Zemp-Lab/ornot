% See LICENSE for license details.

% GENERATED CODE

classdef VsxPageSetDataLayoutParameters
	properties
		precedence(1,3)             uint32 % ZBP.LayoutPrecedence
		page_count(1,1)             uint32
		stack_height(1,1)           uint32
		stack_channel_count(1,1)    uint32
		units_per_stack(1,1)        uint32
		unit_indices_offset(1,1)    int32
		channel_mapping_offset(1,1) int32
	end

	properties (Constant)
		byteSize(1,1) uint32 = 36
	end

	methods
		function bytes = toBytes(obj)
			arguments (Input)
				obj(1,1) ZBP.VsxPageSetDataLayoutParameters
			end
			arguments (Output)
				bytes uint8
			end
			bytes = zeros(1, ZBP.VsxPageSetDataLayoutParameters.byteSize);
			bytes(1:12)  = typecast(obj.precedence(:),             'uint8');
			bytes(13:16) = typecast(obj.page_count(:),             'uint8');
			bytes(17:20) = typecast(obj.stack_height(:),           'uint8');
			bytes(21:24) = typecast(obj.stack_channel_count(:),    'uint8');
			bytes(25:28) = typecast(obj.units_per_stack(:),        'uint8');
			bytes(29:32) = typecast(obj.unit_indices_offset(:),    'uint8');
			bytes(33:36) = typecast(obj.channel_mapping_offset(:), 'uint8');
		end
	end

	methods (Static)
		function out = fromBytes(bytes)
			arguments (Input)
				bytes uint8
			end
			arguments (Output)
				out(1,1) ZBP.VsxPageSetDataLayoutParameters
			end
			out = ZBP.VsxPageSetDataLayoutParameters;
			out.precedence(:)             = typecast(bytes(1:12),  'uint32');
			out.page_count(:)             = typecast(bytes(13:16), 'uint32');
			out.stack_height(:)           = typecast(bytes(17:20), 'uint32');
			out.stack_channel_count(:)    = typecast(bytes(21:24), 'uint32');
			out.units_per_stack(:)        = typecast(bytes(25:28), 'uint32');
			out.unit_indices_offset(:)    = typecast(bytes(29:32), 'int32');
			out.channel_mapping_offset(:) = typecast(bytes(33:36), 'int32');
		end
	end
end
