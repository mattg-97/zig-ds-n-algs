const std = @import("std");

pub const KVStore = struct {
    buckets: []u32,
    pool: []Entry,
    allocator: std.mem.Allocator,
    free_head: u32,

    const KVStoreError = error{
        NoSpaceLeft,
        NothingHere,
    };

    pub fn init(alloc: std.mem.Allocator, pool_size: u32) KVStore {
        const buckets = try alloc.alloc(u32, 1024);
        const pool = try alloc.alloc(Entry, pool_size);
        @memset(buckets, std.math.maxInt(u32));

        for (pool, 0..) |*entry, i| {
            entry.key = &[_]u8{};
            entry.value = &[_]u8{};
            if (i == pool_size - 1) {
                entry.next = std.math.maxInt(u32);
            } else {
                entry.next = @as(u32, i) + 1;
            }
        }

        return KVStore{
            .buckets = buckets,
            .pool = pool,
            .allocator = alloc,
            .free_head = 0,
        };
    }

    pub fn deinit(self: *KVStore) !void {
        for (self.pool) |e| {
            if (!std.mem.eql(u8, e.key, "")) {
                self.allocator.free(e.key);
                self.allocator.free(e.value);
            }
        }
        self.allocator.free(self.buckets);
        self.allocator.free(self.pool);
    }

    pub fn put(self: *KVStore, key: []const u8, value: []const u8) !void {
        const hash = _hash(key);
        const bucket_index = @as(u32, hash & (self.buckets.len - 1));
        var current_index = self.buckets[bucket_index];
        while (current_index != std.math.maxInt(u32)) {
            var entry = &self.pool[current_index];
            if (std.mem.eql([]u8, entry.key, key)) {
                self.allocator.free(entry.value);
                entry.value = try self.allocator.dupe(u8, value);
                return;
            }
            current_index = entry.next;
        }
        const f_index = try self.get_free_index();
        const val_dupe = try self.allocator.dupe(u8, value);
        const key_dupe = try self.allocator.dupe(u8, key);
        const new_entry = Entry{
            .key = key_dupe,
            .value = val_dupe,
            .next = self.buckets[bucket_index],
        };
        self.pool[f_index] = new_entry;
        self.buckets[hash] = f_index;
    }

    pub fn get(self: *KVStore, key: []const u8) ?[]const u8 {
        const h = _hash(key);
        const bucket_index = @as(u32, h & (self.buckets.len - 1));
        var index = self.buckets[bucket_index];
        while (index != std.math.maxInt(u32)) {
            const e = self.pool[index];
            if (std.mem.eql([]u8, e.key, key)) return e.value;
            index = e.next;
        }
        return null;
    }

    pub fn remove(self: *KVStore, key: []const u8) !void {
        const h = _hash(key);
        const bucket_index = @as(u32, h & (self.buckets.len - 1));
        const index = self.buckets[bucket_index];
        while (index != std.math.maxInt(u32)) {
            const e = self.pool[index];
            if (std.mem.eql(u8, e.key, key)) {
                self.allocator.free(e.key);
                self.allocator.free(e.value);
                return;
            }
            index = e.next;
        }
        return KVStoreError.NothingHere;
    }

    fn get_free_index(self: *KVStore) KVStoreError!u32 {
        const index = self.free_head;
        if (index == std.math.maxInt(u32)) return KVStoreError.NoSpaceLeft;
        self.free_head = self.pool[index].next;
        return index;
    }

    fn _hash(key: []const u8) u32 {
        const prime: u32 = 16777619;
        var h: u32 = 2166136261;

        for (key) |b| {
            h = h ^ @as(u32, b);
            // this tells the compiler that even if the value exceeds maxInt(u32) it will wrap properly
            // we want it to wrap because that is how hashing works.
            h = h *% prime;
        }
        return h;
    }

    const Entry = struct {
        key: []u8,
        value: []u8,
        next: u32,
    };

    const EntryHeader = struct { l_key: u32, l_data: u32 };
};
