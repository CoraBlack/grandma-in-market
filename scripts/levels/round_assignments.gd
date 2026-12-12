extends RefCounted


static func draw_profiles(count: int, seed_value: int) -> Array[int]:
	var draw := RandomNumberGenerator.new()
	draw.seed = seed_value
	return shuffled_indices(count, draw)


static func shuffled_indices(count: int, draw: RandomNumberGenerator) -> Array[int]:
	var order: Array[int] = []
	order.assign(range(count))
	for index in range(count - 1, 0, -1):
		var other := draw.randi_range(0, index)
		var entry := order[index]
		order[index] = order[other]
		order[other] = entry
	return order
