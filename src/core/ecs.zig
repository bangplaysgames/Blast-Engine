const std = @import("std");

/// Entity handle - just a unique ID
pub const Entity = struct {
    id: u64,
    generation: u32,

    pub fn isValid(self: Entity) bool {
        return self.id != 0;
    }
};

/// Component type ID
pub const ComponentTypeId = u32;

/// Sparse set ECS implementation
/// This will be our archetype-based ECS foundation
pub const World = struct {
    allocator: std.mem.Allocator,
    next_entity_id: u64,
    entity_count: usize,

    pub fn init(allocator: std.mem.Allocator) !*World {
        const world = try allocator.create(World);
        world.* = .{
            .allocator = allocator,
            .next_entity_id = 1,
            .entity_count = 0,
        };
        return world;
    }

    pub fn deinit(self: *World) void {
        self.allocator.destroy(self);
    }

    pub fn createEntity(self: *World) Entity {
        const entity = Entity{
            .id = self.next_entity_id,
            .generation = 0,
        };
        self.next_entity_id += 1;
        self.entity_count += 1;
        return entity;
    }

    pub fn destroyEntity(self: *World, entity: Entity) void {
        _ = entity;
        self.entity_count -= 1;
        // TODO: Implement entity destruction
    }

    pub fn isAlive(self: *World, entity: Entity) bool {
        _ = self;
        return entity.isValid();
    }
};

test "world creation" {
    const allocator = std.testing.allocator;

    const world = try World.init(allocator);
    defer world.deinit();

    try std.testing.expect(world.entity_count == 0);
}

test "entity creation" {
    const allocator = std.testing.allocator;

    const world = try World.init(allocator);
    defer world.deinit();

    const entity1 = world.createEntity();
    const entity2 = world.createEntity();

    try std.testing.expect(entity1.id != entity2.id);
    try std.testing.expect(world.entity_count == 2);
    try std.testing.expect(world.isAlive(entity1));
    try std.testing.expect(world.isAlive(entity2));
}
