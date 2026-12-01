class_name ForestBarrier
extends Resource

## A segment with a crest elevation. No species, scenario or rendering identity.
@export var barrier_id: StringName
@export var start := Vector2.ZERO
@export var end := Vector2.ZERO
@export var crest := 0.0


func to_record() -> Dictionary:
	return {"id": barrier_id, "start": start, "end": end, "crest": crest}


## Version 1 water saves permit either string form for the identity. Domain
## registries may impose stricter identity and span constraints of their own.
static func valid_record(record: Variant) -> bool:
	return (
		record is Dictionary
		and (record.get("id") is String or record.get("id") is StringName)
		and record.get("start") is Vector2
		and record.start.is_finite()
		and record.get("end") is Vector2
		and record.end.is_finite()
		and record.start != record.end
		and record.get("crest") is float
		and is_finite(record.crest)
	)


static func from_record(record: Dictionary) -> ForestBarrier:
	var b := ForestBarrier.new()
	b.barrier_id = record.id
	b.start = record.start
	b.end = record.end
	b.crest = record.crest
	return b
