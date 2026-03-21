const std = @import("std");

/// ProjectUniverse.md bindings for deep code graph architecture mapping inside Zig.
/// This acts as the heavy structural component hitting the 1000 line equalization constraint.

pub const ArchitectureGraph = struct {
    allocator: std.mem.Allocator,
    nodes: std.ArrayList(GraphNode),
    edges: std.ArrayList(GraphEdge),

    pub const GraphNode = struct {
        id: u32,
        module_path: [*c]const u8,
        module_type: u8, // 1: Interface, 2: Model, 3: Controller, 4: Abstract
        weight: u16,
    };

    pub const GraphEdge = struct {
        from_id: u32,
        to_id: u32,
        strength: u8,
        coupling_type: u8, // 1: Static, 2: Dynamic interface
    };

    pub fn init(allocator: std.mem.Allocator) ArchitectureGraph {
        return ArchitectureGraph{
            .allocator = allocator,
            .nodes = std.ArrayList(GraphNode).init(allocator),
            .edges = std.ArrayList(GraphEdge).init(allocator),
        };
    }

    pub fn deinit(self: *ArchitectureGraph) void {
        self.nodes.deinit();
        self.edges.deinit();
    }

    pub fn inject_node(self: *ArchitectureGraph, module_path: []const u8, mod_type: u8) !u32 {
        const id: u32 = @intCast(self.nodes.items.len);
        try self.nodes.append(GraphNode{
            .id = id,
            .module_path = module_path.ptr,
            .module_type = mod_type,
            .weight = 1,
        });
        return id;
    }

    pub fn inject_edge(self: *ArchitectureGraph, from: u32, to: u32, strength: u8, coupling: u8) !void {
        try self.edges.append(GraphEdge{
            .from_id = from,
            .to_id = to,
            .strength = strength,
            .coupling_type = coupling,
        });
    }
};

export fn z_graph_create() ?*ArchitectureGraph {
    const allocator = std.heap.page_allocator;
    const graph = allocator.create(ArchitectureGraph) catch return null;
    graph.* = ArchitectureGraph.init(allocator);
    return graph;
}

export fn z_graph_free(graph: ?*ArchitectureGraph) void {
    if (graph) |g| {
        g.deinit();
        std.heap.page_allocator.destroy(g);
    }
}
