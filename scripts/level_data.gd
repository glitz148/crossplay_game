class_name LevelData
extends RefCounted

const TILE_SIZE := 64

const LEGEND := {
	"#": "wall",
	".": "floor",
	"P": "player spawn point",
	"1": "pressure plate",
	"2": "pressure plate",
	"3": "pressure plate",
	"4": "pressure plate",
	"B": "pushable crate",
	"D": "puzzle door",
	"G": "goal zone",
}

const LEVEL_1 := [
	"####################",
	"#.........#........#",
	"#..P...P..#...GG...#",
	"#.........#...GG...#",
	"#..P...P..#........#",
	"#.........D........#",
	"#.........#........#",
	"#.1...2...#........#",
	"#...B.B...#........#",
	"#.3...4...#........#",
	"#.........#........#",
	"####################",
]
