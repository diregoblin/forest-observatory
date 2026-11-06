#pragma once
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/callable.hpp>
#include <limits>
#include <algorithm>
#include <cmath>
#include <vector>

// Geometry index only. Callers supply current points on every query; finite
// food/status/decision state stays in its existing model owner.
class ForestAnimalQueriesNative : public RefCounted {
    GDCLASS(ForestAnimalQueriesNative, RefCounted);
    std::vector<int64_t> heads, next;
    int width = 0;
    double bin_m = 1;
protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("rebuild", "points", "alive", "extent", "bin_m"), &ForestAnimalQueriesNative::rebuild);
        ClassDB::bind_method(D_METHOD("nearby", "point", "radius", "current_points"), &ForestAnimalQueriesNative::nearby);
        ClassDB::bind_method(D_METHOD("select_target", "points", "state", "traits", "query", "depth", "resolution", "cell_size"), &ForestAnimalQueriesNative::select_target);
        ClassDB::bind_method(D_METHOD("movement", "query", "depth", "traffic", "resolution", "cell_size", "height"), &ForestAnimalQueriesNative::movement);
    }
public:
    Dictionary movement(const Dictionary &q, const PackedFloat64Array &depth, const PackedFloat64Array &traffic,
            int resolution, double cell_size, const Callable &height) const {
        Dictionary result;
        const Vector3 point = q.get("point", Vector3()), home = q.get("home", Vector3());
        Vector3 direction = q.get("direction", Vector3());
        const Vector3 danger = q.get("danger", Vector3(INFINITY, INFINITY, INFINITY));
        const double extent = q.get("extent", 0.0), distance = q.get("distance", -1.0);
        const double flight = q.get("flight", 0.0), preference = q.get("trail_preference", 0.0), drag = q.get("drag", 0.0);
        const double flood = q.get("flood", 0.0), range = q.get("home_range", 0.0);
        const double swim_fraction = q.get("swim_fraction", 1.0), slope = q.get("slope", 0.0);
        const bool habitat = q.get("habitat", false), can_swim = q.get("can_swim", false), escaping = danger.is_finite();
        if (!point.is_finite() || !home.is_finite() || !direction.is_finite() || !std::isfinite(extent) || extent <= 0 ||
                !std::isfinite(distance) || distance < 0 || !height.is_valid() || resolution <= 0 ||
                depth.size() != int64_t(resolution) * resolution || (habitat && traffic.size() != depth.size()) ||
                !std::isfinite(cell_size) || cell_size <= 0 || !std::isfinite(flight) || !std::isfinite(preference) ||
                !std::isfinite(drag) || !std::isfinite(flood) || !std::isfinite(range) || !std::isfinite(swim_fraction) || !std::isfinite(slope)) return result;
        auto cell = [&](const Vector3 &p) {
            return std::clamp(int(p.z / cell_size), 0, resolution - 1) * resolution + std::clamp(int(p.x / cell_size), 0, resolution - 1);
        };
        auto dry = [&](const Vector3 &p) { return depth[cell(p)] <= flood; };
        auto trail = [&](const Vector3 &p) {
            const double t = std::clamp((traffic[cell(p)] - .025) / (.35 - .025), 0.0, 1.0);
            return t * t * (3 - 2 * t);
        };
        auto effort = [&](const Vector3 &p) { return (!habitat || flight > 0 || drag <= 0) ? 1.0 : 1.0 + drag * (1.0 - trail(p)); };
        constexpr double pi = 3.14159265358979323846;
        if (!escaping && habitat && preference > 0 && flight <= 0 && dry(point) && distance > 0) {
            const double probe = std::max(cell_size * 1.5, distance * 3.0);
            Vector3 best = direction;
            double best_score = -std::numeric_limits<double>::infinity();
            for (double angle : {0.0, pi / 6.0, -pi / 6.0}) {
                const Vector3 candidate = direction.rotated(Vector3(0, 1, 0), real_t(angle));
                const Vector3 p = point + candidate * real_t(probe);
                if (p.x <= 0 || p.z <= 0 || p.x >= extent || p.z >= extent) continue;
                const double score = std::cos(angle) + preference * trail(p);
                if (score > best_score) { best_score = score; best = candidate; }
            }
            direction = best;
        }
        Vector3 best = point;
        bool best_swimming = false;
        double best_score = escaping ? double(point.distance_squared_to(danger)) : -std::numeric_limits<double>::infinity();
        for (double angle : {0.0, .785398, -.785398, 1.570796, -1.570796, 2.356194, -2.356194, pi}) {
            Vector3 candidate = point + direction.rotated(Vector3(0, 1, 0), real_t(angle)) * real_t(distance);
            if (candidate.x <= 0 || candidate.z <= 0 || candidate.x >= extent || candidate.z >= extent) continue;
            if (!escaping && candidate.distance_to(home) > range && candidate.distance_to(home) > point.distance_to(home)) continue;
            const bool wet = !dry(candidate) || !dry(point.lerp(candidate, real_t(.5)));
            const bool swimming = can_swim && flight <= 0 && wet;
            if (swimming) candidate = point + direction.rotated(Vector3(0, 1, 0), real_t(angle)) * real_t(distance) * real_t(swim_fraction);
            else if (flight <= 0) candidate = point.lerp(candidate, real_t(1.0 / effort(point.lerp(candidate, real_t(.5)))));
            candidate.y = double(height.call(double(candidate.x), double(candidate.z)));
            if (flight <= 0 && !swimming && std::abs(double(candidate.y) - double(point.y)) > distance * slope) continue;
            if (flight <= 0 && !can_swim && (!dry(candidate) || !dry(point.lerp(candidate, real_t(.5))))) continue;
            const double score = escaping ? double(candidate.distance_squared_to(danger)) : 0.0;
            if (score > best_score) { best = candidate; best_score = score; best_swimming = swimming; }
            if (!escaping) break;
        }
        result["point"] = best; result["swimming"] = best_swimming;
        return result;
    }
    bool rebuild(const PackedVector3Array &points, const PackedByteArray &alive, double extent, double bin_size) {
        if (points.size() != alive.size() || !std::isfinite(extent) || extent <= 0 ||
                !std::isfinite(bin_size) || bin_size <= 0 || extent / bin_size > 4096) return false;
        const int candidate_width = int(std::ceil(extent / bin_size));
        for (int64_t i = 0; i < points.size(); ++i) {
            if (!points[i].is_finite() || alive[i] > 1) return false;
            if (alive[i] && (points[i].x < 0 || points[i].z < 0 ||
                    points[i].x >= extent || points[i].z >= extent)) return false;
        }
        std::vector<int64_t> candidate_heads(candidate_width * candidate_width, -1);
        std::vector<int64_t> candidate_next(points.size(), -1);
        for (int64_t i = points.size(); i-- > 0;) if (alive[i]) {
            const auto point = points[i];
            const int k = int(std::floor(point.z / bin_size)) * candidate_width + int(std::floor(point.x / bin_size));
            candidate_next[i] = candidate_heads[k];
            candidate_heads[k] = i;
        }
        heads.swap(candidate_heads); next.swap(candidate_next);
        width = candidate_width; bin_m = bin_size;
        return true;
    }
    Array nearby(const Vector3 &point, double radius, const PackedVector3Array &points) const {
        Array result;
        if (width <= 0 || points.size() < int64_t(next.size()) || !point.is_finite() ||
                !std::isfinite(radius) || radius < 0) return result;
        const int cx = int(std::floor(point.x / bin_m)), cz = int(std::floor(point.z / bin_m));
        const int count = int(std::min(std::ceil(radius / bin_m), double(width) + std::max(std::abs(cx), std::abs(cz))));
        for (int z = std::max(0, cz - count); z <= std::min(width - 1, cz + count); ++z)
            for (int x = std::max(0, cx - count); x <= std::min(width - 1, cx + count); ++x)
                for (int64_t id = heads[z * width + x]; id >= 0; id = next[id]) {
                    const Vector3 offset = points[id] - point;
                    if (Vector2(offset.x, offset.z).length_squared() <= radius * radius) result.append(id);
                }
        return result;
    }
    Dictionary select_target(const PackedVector3Array &points, const Dictionary &state,
            const Dictionary &traits, const Dictionary &query, const PackedFloat64Array &depth,
            int resolution, double cell_size) const {
        Dictionary result;
        const PackedInt32Array species = state.get("species", PackedInt32Array());
        const PackedByteArray alive = state.get("alive", PackedByteArray());
        const PackedFloat64Array sizes = state.get("size", PackedFloat64Array());
        const PackedFloat64Array carbon = state.get("biomass_c", PackedFloat64Array());
        const PackedFloat64Array fruit = state.get("fruit_c", PackedFloat64Array());
        const PackedFloat64Array edible = traits.get("edible", PackedFloat64Array());
        const PackedFloat64Array height = traits.get("height", PackedFloat64Array());
        if (points.size() != species.size() || alive.size() != points.size() || sizes.size() != points.size() ||
                carbon.size() != points.size() || fruit.size() != points.size() || height.size() != edible.size() ||
                resolution <= 0 || depth.size() != int64_t(resolution) * resolution || !std::isfinite(cell_size) || cell_size <= 0) return result;
        const Vector3 point = query.get("point", Vector3()), home = query.get("home", Vector3()), danger = query.get("danger", Vector3());
        const double sense = query.get("sense", -1.0), range = query.get("home_range", -1.0), flood = query.get("flood", -1.0);
        const double minimum = query.get("minimum_food", -1.0), cover = query.get("cover", -1.0), time = query.get("time", 0.0);
        if (!point.is_finite() || !home.is_finite() || !danger.is_finite() || !std::isfinite(sense) || sense < 0 ||
                !std::isfinite(range) || range < 0 || !std::isfinite(flood) || flood < 0 ||
                !std::isfinite(minimum) || minimum < 0 || !std::isfinite(cover) || !std::isfinite(time)) return result;
        const bool hungry = query.get("hungry", false), fruit_diet = query.get("fruit_diet", false);
        const bool fallback = query.get("vegetation_fallback", false), danger_active = query.get("danger_active", false);
        const int64_t memory = query.get("food_memory", -1);
        const Array memories = query.get("memories", Array());
        std::vector<int64_t> remembered_empty;
        for (int j = 0; j < memories.size(); ++j) {
            const Dictionary item = memories[j];
            if (String(item.get("kind", "")) == "plant" && int64_t(item.get("source", -1)) >= 0 &&
                    double(item.get("empty_until_s", 0.0)) > time) remembered_empty.push_back(item["source"]);
        }
        int64_t target = -1, checks = 0;
        double score = std::numeric_limits<double>::infinity();
        const Array candidates = nearby(point, sense, points);
        for (int j = 0; j < candidates.size(); ++j) {
            const int64_t id = candidates[j];
            ++checks;
            if (!alive[id]) continue;
            if (hungry && std::find(remembered_empty.begin(), remembered_empty.end(), id) != remembered_empty.end()) continue;
            const int s = species[id];
            if (s < 0 || s >= edible.size()) return {};
            if (hungry) {
                double food = carbon[id] * edible[s];
                if (fruit_diet && (fruit[id] >= minimum || !fallback)) food = fruit[id];
                if (food < minimum) continue;
            } else if (height[s] * sizes[id] < cover) continue;
            double distance = point.distance_to(points[id]);
            if (points[id].distance_to(home) > range) continue;
            if (danger_active && points[id].distance_to(danger) < sense) distance += sense;
            if (memory == id) distance *= .75;
            if (distance < score) {
                const int x = std::clamp(int(points[id].x / cell_size), 0, resolution - 1);
                const int z = std::clamp(int(points[id].z / cell_size), 0, resolution - 1);
                if (depth[z * resolution + x] <= flood) { target = id; score = distance; }
            }
        }
        result["target"] = target; result["score"] = score; result["checks"] = checks;
        return result;
    }
};
