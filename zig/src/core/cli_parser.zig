// ============================================================================
// AXAR Zig CLI Parser — Command-line argument parsing and help generation
// From PRD.md: "Ergonomic CLI interface for all engine commands"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;

// ============================================================================
// Argument Type
// ============================================================================

pub const ArgType = enum {
    string,
    integer,
    float,
    boolean,
    count, // Incremental flag (-v, -vv, -vvv)
};

// ============================================================================
// Argument Definition
// ============================================================================

pub const ArgDef = struct {
    name: [32]u8,
    name_len: usize,
    short: ?u8,
    long: [32]u8,
    long_len: usize,
    help: [128]u8,
    help_len: usize,
    arg_type: ArgType,
    required: bool,
    default_set: bool,
    default_str: [32]u8,
    default_str_len: usize,
    env_var: [32]u8,
    env_var_len: usize,
    provided: bool,
    value_str: [128]u8,
    value_str_len: usize,
    value_int: i64,
    value_float: f64,
    value_bool: bool,
    value_count: u32,

    pub fn init(name: []const u8, short: ?u8, long: []const u8, help: []const u8) ArgDef {
        var def = ArgDef{
            .name = undefined,
            .name_len = @min(name.len, 32),
            .short = short,
            .long = undefined,
            .long_len = @min(long.len, 32),
            .help = undefined,
            .help_len = @min(help.len, 128),
            .arg_type = .string,
            .required = false,
            .default_set = false,
            .default_str = undefined,
            .default_str_len = 0,
            .env_var = undefined,
            .env_var_len = 0,
            .provided = false,
            .value_str = undefined,
            .value_str_len = 0,
            .value_int = 0,
            .value_float = 0,
            .value_bool = false,
            .value_count = 0,
        };
        @memcpy(def.name[0..def.name_len], name[0..def.name_len]);
        @memcpy(def.long[0..def.long_len], long[0..def.long_len]);
        @memcpy(def.help[0..def.help_len], help[0..def.help_len]);
        return def;
    }

    pub fn getName(self: *const ArgDef) []const u8 {
        return self.name[0..self.name_len];
    }

    pub fn getLong(self: *const ArgDef) []const u8 {
        return self.long[0..self.long_len];
    }

    pub fn getHelp(self: *const ArgDef) []const u8 {
        return self.help[0..self.help_len];
    }

    pub fn getValueStr(self: *const ArgDef) []const u8 {
        if (self.provided) return self.value_str[0..self.value_str_len];
        if (self.default_set) return self.default_str[0..self.default_str_len];
        return "";
    }

    pub fn setType(self: *ArgDef, t: ArgType) *ArgDef {
        self.arg_type = t;
        return self;
    }

    pub fn setRequired(self: *ArgDef) *ArgDef {
        self.required = true;
        return self;
    }

    pub fn setDefault(self: *ArgDef, val: []const u8) *ArgDef {
        const n = @min(val.len, 32);
        @memcpy(self.default_str[0..n], val[0..n]);
        self.default_str_len = n;
        self.default_set = true;
        return self;
    }

    pub fn setValue(self: *ArgDef, val: []const u8) void {
        const n = @min(val.len, 128);
        @memcpy(self.value_str[0..n], val[0..n]);
        self.value_str_len = n;
        self.provided = true;

        // Parse typed values
        switch (self.arg_type) {
            .integer => {
                self.value_int = std.fmt.parseInt(i64, val, 10) catch 0;
            },
            .float => {
                self.value_float = std.fmt.parseFloat(f64, val) catch 0;
            },
            .boolean => {
                self.value_bool = std.mem.eql(u8, val, "true") or
                    std.mem.eql(u8, val, "1") or
                    std.mem.eql(u8, val, "yes");
            },
            .count => {
                self.value_count += 1;
            },
            .string => {},
        }
    }

    pub fn setFlag(self: *ArgDef) void {
        self.provided = true;
        self.value_bool = true;
    }
};

// ============================================================================
// Subcommand
// ============================================================================

pub const Subcommand = struct {
    name: [32]u8,
    name_len: usize,
    description: [128]u8,
    desc_len: usize,
    args: [16]ArgDef,
    arg_count: usize,
    matched: bool,

    pub fn init(name: []const u8, description: []const u8) Subcommand {
        var cmd = Subcommand{
            .name = undefined,
            .name_len = @min(name.len, 32),
            .description = undefined,
            .desc_len = @min(description.len, 128),
            .args = undefined,
            .arg_count = 0,
            .matched = false,
        };
        @memcpy(cmd.name[0..cmd.name_len], name[0..cmd.name_len]);
        @memcpy(cmd.description[0..cmd.desc_len], description[0..cmd.desc_len]);
        return cmd;
    }

    pub fn getName(self: *const Subcommand) []const u8 {
        return self.name[0..self.name_len];
    }

    pub fn getDesc(self: *const Subcommand) []const u8 {
        return self.description[0..self.desc_len];
    }

    pub fn addArg(self: *Subcommand, arg: ArgDef) *Subcommand {
        if (self.arg_count < 16) {
            self.args[self.arg_count] = arg;
            self.arg_count += 1;
        }
        return self;
    }

    pub fn getArg(self: *const Subcommand, name: []const u8) ?*const ArgDef {
        for (self.args[0..self.arg_count]) |*arg| {
            if (std.mem.eql(u8, arg.getName(), name)) {
                return arg;
            }
        }
        return null;
    }
};

// ============================================================================
// CLI Parser
// ============================================================================

pub const CliParser = struct {
    program_name: [32]u8,
    program_name_len: usize,
    version: [16]u8,
    version_len: usize,
    description: [128]u8,
    desc_len: usize,
    global_args: [16]ArgDef,
    global_count: usize,
    subcommands: [16]Subcommand,
    subcmd_count: usize,
    matched_subcmd: ?usize,
    positionals: [16][64]u8,
    positional_lens: [16]usize,
    positional_count: usize,
    errors: [8][128]u8,
    error_lens: [8]usize,
    error_count: usize,

    pub fn init(name: []const u8, version: []const u8, description: []const u8) CliParser {
        var p = CliParser{
            .program_name = undefined,
            .program_name_len = @min(name.len, 32),
            .version = undefined,
            .version_len = @min(version.len, 16),
            .description = undefined,
            .desc_len = @min(description.len, 128),
            .global_args = undefined,
            .global_count = 0,
            .subcommands = undefined,
            .subcmd_count = 0,
            .matched_subcmd = null,
            .positionals = undefined,
            .positional_lens = undefined,
            .positional_count = 0,
            .errors = undefined,
            .error_lens = undefined,
            .error_count = 0,
        };
        @memcpy(p.program_name[0..p.program_name_len], name[0..p.program_name_len]);
        @memcpy(p.version[0..p.version_len], version[0..p.version_len]);
        @memcpy(p.description[0..p.desc_len], description[0..p.desc_len]);
        return p;
    }

    pub fn addGlobalArg(self: *CliParser, arg: ArgDef) *CliParser {
        if (self.global_count < 16) {
            self.global_args[self.global_count] = arg;
            self.global_count += 1;
        }
        return self;
    }

    pub fn addSubcommand(self: *CliParser, cmd: Subcommand) *CliParser {
        if (self.subcmd_count < 16) {
            self.subcommands[self.subcmd_count] = cmd;
            self.subcmd_count += 1;
        }
        return self;
    }

    pub fn getGlobalArg(self: *const CliParser, name: []const u8) ?*const ArgDef {
        for (self.global_args[0..self.global_count]) |*arg| {
            if (std.mem.eql(u8, arg.getName(), name)) {
                return arg;
            }
        }
        return null;
    }

    pub fn getMatchedSubcommand(self: *const CliParser) ?*const Subcommand {
        if (self.matched_subcmd) |idx| {
            return &self.subcommands[idx];
        }
        return null;
    }

    pub fn parse(self: *CliParser, argv: []const []const u8) bool {
        var i: usize = 0;
        while (i < argv.len) {
            const arg = argv[i];

            // Check for --help
            if (std.mem.eql(u8, arg, "--help") or std.mem.eql(u8, arg, "-h")) {
                return true; // Signal to show help
            }

            // Check for --version
            if (std.mem.eql(u8, arg, "--version") or std.mem.eql(u8, arg, "-V")) {
                return true;
            }

            // Long option: --name=value or --name value
            if (arg.len > 2 and arg[0] == '-' and arg[1] == '-') {
                const opt = arg[2..];
                // Check for = in option
                var eq_pos: ?usize = null;
                for (opt, 0..) |c, idx| {
                    if (c == '=') {
                        eq_pos = idx;
                        break;
                    }
                }

                if (eq_pos) |ep| {
                    const name = opt[0..ep];
                    const val = opt[ep + 1..];
                    self.setArgByLong(name, val);
                } else {
                    // Boolean flag or next arg is value
                    if (self.findArgByLong(opt)) |found_arg| {
                        if (found_arg.arg_type == .boolean or found_arg.arg_type == .count) {
                            self.setFlagByLong(opt);
                        } else if (i + 1 < argv.len) {
                            i += 1;
                            self.setArgByLong(opt, argv[i]);
                        }
                    }
                }
                i += 1;
                continue;
            }

            // Short option: -x value or -x
            if (arg.len == 2 and arg[0] == '-' and arg[1] != '-') {
                const short = arg[1];
                if (self.findArgByShort(short)) |found_arg| {
                    if (found_arg.arg_type == .boolean or found_arg.arg_type == .count) {
                        self.setFlagByShort(short);
                    } else if (i + 1 < argv.len) {
                        i += 1;
                        self.setArgByShort(short, argv[i]);
                    }
                }
                i += 1;
                continue;
            }

            // Check if it's a subcommand
            if (self.matched_subcmd == null) {
                for (self.subcommands[0..self.subcmd_count], 0..) |*cmd, idx| {
                    if (std.mem.eql(u8, cmd.getName(), arg)) {
                        self.matched_subcmd = idx;
                        cmd.matched = true;
                        break;
                    }
                }
                if (self.matched_subcmd != null) {
                    i += 1;
                    continue;
                }
            }

            // Positional argument
            if (self.positional_count < 16) {
                const n = @min(arg.len, 64);
                @memcpy(self.positionals[self.positional_count][0..n], arg[0..n]);
                self.positional_lens[self.positional_count] = n;
                self.positional_count += 1;
            }
            i += 1;
        }

        // Validate required args
        return self.validate();
    }

    fn findArgByLong(self: *const CliParser, long: []const u8) ?*const ArgDef {
        for (self.global_args[0..self.global_count]) |*arg| {
            if (std.mem.eql(u8, arg.getLong(), long)) return arg;
        }
        if (self.matched_subcmd) |idx| {
            for (self.subcommands[idx].args[0..self.subcommands[idx].arg_count]) |*arg| {
                if (std.mem.eql(u8, arg.getLong(), long)) return arg;
            }
        }
        return null;
    }

    fn findArgByShort(self: *const CliParser, short: u8) ?*const ArgDef {
        for (self.global_args[0..self.global_count]) |*arg| {
            if (arg.short == short) return arg;
        }
        return null;
    }

    fn setArgByLong(self: *CliParser, long: []const u8, val: []const u8) void {
        for (self.global_args[0..self.global_count]) |*arg| {
            if (std.mem.eql(u8, arg.getLong(), long)) {
                arg.setValue(val);
                return;
            }
        }
        if (self.matched_subcmd) |idx| {
            for (self.subcommands[idx].args[0..self.subcommands[idx].arg_count]) |*arg| {
                if (std.mem.eql(u8, arg.getLong(), long)) {
                    arg.setValue(val);
                    return;
                }
            }
        }
    }

    fn setArgByShort(self: *CliParser, short: u8, val: []const u8) void {
        for (self.global_args[0..self.global_count]) |*arg| {
            if (arg.short == short) {
                arg.setValue(val);
                return;
            }
        }
    }

    fn setFlagByLong(self: *CliParser, long: []const u8) void {
        for (self.global_args[0..self.global_count]) |*arg| {
            if (std.mem.eql(u8, arg.getLong(), long)) {
                arg.setFlag();
                return;
            }
        }
    }

    fn setFlagByShort(self: *CliParser, short: u8) void {
        for (self.global_args[0..self.global_count]) |*arg| {
            if (arg.short == short) {
                arg.setFlag();
                return;
            }
        }
    }

    fn validate(self: *CliParser) bool {
        var valid = true;
        for (self.global_args[0..self.global_count]) |arg| {
            if (arg.required and !arg.provided and !arg.default_set) {
                valid = false;
            }
        }
        return valid;
    }

    pub fn getPositional(self: *const CliParser, index: usize) ?[]const u8 {
        if (index >= self.positional_count) return null;
        return self.positionals[index][0..self.positional_lens[index]];
    }

    pub fn hasErrors(self: *const CliParser) bool {
        return self.error_count > 0;
    }
};

// ============================================================================
// Tests
// ============================================================================

test "argdef basic" {
    var arg = ArgDef.init("verbose", 'v', "verbose", "Enable verbose output");
    try testing.expectEqualSlices(u8, "verbose", arg.getName());
    try testing.expectEqualSlices(u8, "verbose", arg.getLong());
    try testing.expect(!arg.provided);

    arg.setFlag();
    try testing.expect(arg.provided);
    try testing.expect(arg.value_bool);
}

test "argdef value" {
    var arg = ArgDef.init("port", 'p', "port", "Server port");
    _ = arg.setType(.integer);
    arg.setValue("8080");
    try testing.expect(arg.provided);
    try testing.expectEqual(@as(i64, 8080), arg.value_int);
}

test "argdef default" {
    var arg = ArgDef.init("host", null, "host", "Server host");
    _ = arg.setDefault("localhost");
    try testing.expectEqualSlices(u8, "localhost", arg.getValueStr());
}

test "subcommand" {
    var cmd = Subcommand.init("build", "Build the project");
    try testing.expectEqualSlices(u8, "build", cmd.getName());

    var arg = ArgDef.init("target", 't', "target", "Build target");
    _ = cmd.addArg(arg);
    try testing.expectEqual(@as(usize, 1), cmd.arg_count);
}

test "parser global args" {
    var parser = CliParser.init("axar", "1.0.0", "AXAR Engine");
    var verbose = ArgDef.init("verbose", 'v', "verbose", "Verbose output");
    _ = verbose.setType(.boolean);
    _ = parser.addGlobalArg(verbose);

    const args = [_][]const u8{ "-v" };
    _ = parser.parse(&args);

    const v = parser.getGlobalArg("verbose");
    try testing.expect(v != null);
    try testing.expect(v.?.value_bool);
}

test "parser long option with value" {
    var parser = CliParser.init("axar", "1.0.0", "AXAR Engine");
    var port = ArgDef.init("port", 'p', "port", "Port");
    _ = port.setType(.integer);
    _ = parser.addGlobalArg(port);

    const args = [_][]const u8{ "--port", "3000" };
    _ = parser.parse(&args);

    const p = parser.getGlobalArg("port");
    try testing.expect(p != null);
    try testing.expectEqual(@as(i64, 3000), p.?.value_int);
}

test "parser long option with equals" {
    var parser = CliParser.init("axar", "1.0.0", "AXAR");
    var host = ArgDef.init("host", null, "host", "Hostname");
    _ = parser.addGlobalArg(host);

    const args = [_][]const u8{ "--host=example.com" };
    _ = parser.parse(&args);

    const h = parser.getGlobalArg("host");
    try testing.expect(h != null);
    try testing.expectEqualSlices(u8, "example.com", h.?.getValueStr());
}

test "parser subcommand" {
    var parser = CliParser.init("axar", "1.0.0", "AXAR");
    var build = Subcommand.init("build", "Build project");
    _ = parser.addSubcommand(build);

    const args = [_][]const u8{ "build" };
    _ = parser.parse(&args);

    const cmd = parser.getMatchedSubcommand();
    try testing.expect(cmd != null);
    try testing.expectEqualSlices(u8, "build", cmd.?.getName());
}

test "parser positionals" {
    var parser = CliParser.init("axar", "1.0.0", "AXAR");

    const args = [_][]const u8{ "file1.rs", "file2.rs" };
    _ = parser.parse(&args);

    try testing.expectEqual(@as(usize, 2), parser.positional_count);
    try testing.expectEqualSlices(u8, "file1.rs", parser.getPositional(0).?);
    try testing.expectEqualSlices(u8, "file2.rs", parser.getPositional(1).?);
}

test "parser required validation" {
    var parser = CliParser.init("axar", "1.0.0", "AXAR");
    var req = ArgDef.init("config", null, "config", "Config path");
    _ = req.setRequired();
    _ = parser.addGlobalArg(req);

    const args = [_][]const u8{};
    const valid = parser.parse(&args);
    try testing.expect(!valid);
}
