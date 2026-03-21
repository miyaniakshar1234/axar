const std = @import("std");

/// The Deep AST Structural Analysis Engine
/// Implementing the "Code Intelligence" bounds from ProjectUniverse.md and Parallelengine.md

pub const AstNode = struct {
    type_id: u8, // 1: Function, 2: Class, 3: Interface, 4: Variable
    name_ptr: [*c]const u8,
    name_len: usize,
    start_byte: u32,
    end_byte: u32,
    complexity: u16,
    is_exported: bool,
};

pub const AstTree = struct {
    allocator: std.mem.Allocator,
    nodes: std.ArrayList(AstNode),
    source_code: []const u8,

    pub fn init(allocator: std.mem.Allocator, source: []const u8) AstTree {
        return AstTree{
            .allocator = allocator,
            .nodes = std.ArrayList(AstNode).init(allocator),
            .source_code = source,
        };
    }

    pub fn deinit(self: *AstTree) void {
        self.nodes.deinit();
    }

    /// Primary analysis loop simulating tree-sitter bounds
    pub fn parse(self: *AstTree) !void {
        var cursor: usize = 0;
        var in_function: bool = false;
        var current_complexity: u16 = 0;
        
        // Highly optimized loop parsing source directly in Zig Memory bounds
        while (cursor < self.source_code.len) {
            const char = self.source_code[cursor];
            
            // Simulating cyclomatic branch counting natively without python overhead
            if (char == 'i' and cursor + 2 < self.source_code.len) {
                if (std.mem.eql(u8, self.source_code[cursor..cursor+3], "if ")) {
                    current_complexity += 1;
                }
            }
            if (char == 'f' and cursor + 3 < self.source_code.len) {
                if (std.mem.eql(u8, self.source_code[cursor..cursor+4], "for ")) {
                    current_complexity += 1;
                }
            }
            
            // Simulating Function declaration extraction (Rust, Python, Go, Zig)
            if (!in_function and is_func_decl(self.source_code, cursor)) {
                in_function = true;
                const func_name = extract_name(self.source_code, cursor);
                
                try self.nodes.append(AstNode{
                    .type_id = 1,
                    .name_ptr = func_name.ptr,
                    .name_len = func_name.len,
                    .start_byte = @intCast(cursor),
                    .end_byte = 0, // Unresolved until end
                    .complexity = current_complexity,
                    .is_exported = is_exported(self.source_code, cursor),
                });
                
                current_complexity = 0; // Reset for next func
            }
            cursor += 1;
        }
    }
    
    // Minimalistic Pattern Matching for Polyglot definitions
    fn is_func_decl(src: []const u8, idx: usize) bool {
        if (idx + 3 < src.len and std.mem.eql(u8, src[idx..idx+3], "def")) return true;
        if (idx + 2 < src.len and std.mem.eql(u8, src[idx..idx+2], "fn")) return true;
        if (idx + 4 < src.len and std.mem.eql(u8, src[idx..idx+4], "func")) return true;
        return false;
    }
    
    fn is_exported(src: []const u8, idx: usize) bool {
        // Rust 'pub fn', Zig 'export fn' or 'pub fn'
        if (idx >= 4) {
            if (std.mem.eql(u8, src[idx-4..idx], "pub ")) return true;
        }
        if (idx >= 7) {
            if (std.mem.eql(u8, src[idx-7..idx], "export ")) return true;
        }
        return false;
    }

    fn extract_name(src: []const u8, idx: usize) []const u8 {
        var start = idx;
        while (start < src.len and src[start] != ' ') start += 1;
        while (start < src.len and src[start] == ' ') start += 1;
        
        var end = start;
        while (end < src.len and src[end] != '(' and src[end] != ' ') end += 1;
        
        if (start < end and end <= src.len) {
            return src[start..end];
        }
        return "unknown";
    }
};

// ==========================================
// C-ABI EXPORT BOUNDARIES
// ==========================================

export fn z_ast_parse(source_ptr: [*c]const u8, source_len: usize, out_len: *usize) ?*AstTree {
    const allocator = std.heap.page_allocator;
    const source = source_ptr[0..source_len];
    
    var tree = allocator.create(AstTree) catch return null;
    tree.* = AstTree.init(allocator, source);
    
    tree.parse() catch {
        tree.deinit();
        allocator.destroy(tree);
        return null;
    };
    
    out_len.* = tree.nodes.items.len;
    return tree;
}

export fn z_ast_get_node(tree_ptr: *AstTree, idx: usize, out_node: *AstNode) bool {
    if (idx >= tree_ptr.nodes.items.len) return false;
    out_node.* = tree_ptr.nodes.items[idx];
    return true;
}

export fn z_ast_free(tree_ptr: ?*AstTree) void {
    if (tree_ptr) |tree| {
        tree.deinit();
        std.heap.page_allocator.destroy(tree);
    }
}
