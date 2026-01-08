const std = @import("std");

/// Log level severity
pub const LogLevel = enum(u8) {
    debug = 0,
    info = 1,
    warn = 2,
    err = 3,

    pub fn asText(self: LogLevel) []const u8 {
        return switch (self) {
            .debug => "DEBUG",
            .info => "INFO",
            .warn => "WARN",
            .err => "ERROR",
        };
    }
};

/// Global logger instance
var global_logger: ?*Logger = null;
var logger_mutex = std.Thread.Mutex{};

/// Logger that writes to both stdout and a file
pub const Logger = struct {
    file: std.fs.File,
    allocator: std.mem.Allocator,
    min_level: LogLevel = .debug,

    /// Initialize the logger with a file path
    pub fn init(allocator: std.mem.Allocator, log_file_path: []const u8) !*Logger {
        // Create logs directory if it doesn't exist
        std.fs.cwd().makeDir("logs") catch |mkdir_err| {
            if (mkdir_err != error.PathAlreadyExists) return mkdir_err;
        };

        // Open log file for writing (create or truncate)
        const file = try std.fs.cwd().createFile(log_file_path, .{ .truncate = true });

        const logger = try allocator.create(Logger);
        logger.* = .{
            .file = file,
            .allocator = allocator,
        };

        // Set as global logger
        logger_mutex.lock();
        defer logger_mutex.unlock();
        global_logger = logger;

        return logger;
    }

    /// Clean up logger resources
    pub fn deinit(self: *Logger) void {
        logger_mutex.lock();
        defer logger_mutex.unlock();

        self.file.close();
        if (global_logger == self) {
            global_logger = null;
        }
        self.allocator.destroy(self);
    }

    /// Log a message at the specified level
    pub fn log(
        self: *Logger,
        comptime level: LogLevel,
        comptime format: []const u8,
        args: anytype,
    ) void {
        if (@intFromEnum(level) < @intFromEnum(self.min_level)) return;

        logger_mutex.lock();
        defer logger_mutex.unlock();

        // Get timestamp
        const timestamp = std.time.milliTimestamp();
        const seconds = @divFloor(timestamp, 1000);
        const millis = @mod(timestamp, 1000);

        // Format message to buffer
        var buf: [4096]u8 = undefined;
        const msg = std.fmt.bufPrint(&buf, "[{d}.{d:0>3}] {s}: " ++ format ++ "\n", .{ seconds, millis, level.asText() } ++ args) catch return;

        // Write to file
        _ = self.file.writeAll(msg) catch return;
    }

    /// Set minimum log level
    pub fn setMinLevel(self: *Logger, level: LogLevel) void {
        self.min_level = level;
    }

    /// Flush log file to disk
    pub fn flush(self: *Logger) void {
        self.file.sync() catch {};
    }
};

/// Custom panic handler that logs to file before crashing
pub fn panicHandler(msg: []const u8, error_return_trace: ?*std.builtin.StackTrace, ret_addr: ?usize) noreturn {
    logger_mutex.lock();
    defer logger_mutex.unlock();

    if (global_logger) |logger| {
        _ = logger.file.writeAll("\n=== PANIC ===\n") catch {};
        _ = logger.file.writeAll(msg) catch {};
        _ = logger.file.writeAll("\n") catch {};

        if (error_return_trace) |trace| {
            var buf: [1024]u8 = undefined;
            const trace_msg = std.fmt.bufPrint(&buf, "Stack trace: {any}\n", .{trace}) catch "Stack trace unavailable\n";
            _ = logger.file.writeAll(trace_msg) catch {};
        }
        if (ret_addr) |addr| {
            var buf: [128]u8 = undefined;
            const addr_msg = std.fmt.bufPrint(&buf, "Return address: 0x{x}\n", .{addr}) catch "Address unavailable\n";
            _ = logger.file.writeAll(addr_msg) catch {};
        }

        logger.file.sync() catch {};
    }

    // Call default panic handler
    std.builtin.default_panic(msg, error_return_trace, ret_addr);
}

/// Global logging functions that use the global logger
pub fn debug(comptime format: []const u8, args: anytype) void {
    if (global_logger) |logger| {
        logger.log(.debug, format, args);
    }
}

pub fn info(comptime format: []const u8, args: anytype) void {
    if (global_logger) |logger| {
        logger.log(.info, format, args);
    }
}

pub fn warn(comptime format: []const u8, args: anytype) void {
    if (global_logger) |logger| {
        logger.log(.warn, format, args);
    }
}

pub fn err(comptime format: []const u8, args: anytype) void {
    if (global_logger) |logger| {
        logger.log(.err, format, args);
    }
}

/// Get current timestamp as formatted string
pub fn getLogPath() []const u8 {
    return "logs/blast_engine.log";
}
