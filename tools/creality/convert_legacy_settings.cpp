// SPDX-License-Identifier: AGPL-3.0-only
//
// Runs PrusaSlicer's own converter from 2.x to 3.0 settings, for convert.py:
//
//   convert_legacy_settings <settings.ini> [<job.json>]
//
// Prints what came out as JSON: every setting by the group that 3.0 keeps it in, and the
// settings whose default isn't the one of 2.x. With a job, it also writes one profile with
// PrusaSlicer's own writer.
#include "Slic3r/Biz/Config/ConfigLegacy.hpp"
#include "Slic3r/Biz/Config/ConfigSerialize.hpp"
#include "Slic3r/Biz/Config/Legacy/PrintConfig.hpp"
#include "Slic3r/Biz/Preset/IO/PresetSaver.hpp"

#include <fstream>
#include <iostream>
#include <nlohmann/json.hpp>

using namespace Slic3r;
using json = nlohmann::ordered_json;
namespace Preset = Domain::Preset;

namespace {

const std::vector<std::pair<std::string, const Domain::ConfigBox*>> boxes(const Domain::ConfigPackFDM& pack)
{
    return {{"printer", &pack.printer}, {"print", &pack.print}, {"tool", &pack.tool.at(0)},
        {"filament", &pack.filament.at(0)}, {"project", &pack.project}};
}

json all_settings(const Domain::ConfigPackFDM& pack)
{
    json out;
    for (const auto& [name, box] : boxes(pack)) {
        out[name] = json::object();
        for (const auto& item : box->items.all_items()) out[name][item.name()] = {{"value", item}, {"override", false}};
        std::set<std::string> enabled;
        for (const Domain::ConfigItem& item : box->overrides.overridden_items()) enabled.insert(item.name());
        for (const auto& item : box->overrides.all_items()) {
            out[name][item.name()] = {{"value", item}, {"override", true}, {"enabled", enabled.contains(item.name())}};
        }
    }
    return out;
}

// A setting that the source leaves out had 2.x's default there, and gets 3.0's here.
json changed_defaults()
{
    Slic3rLegacy::DynamicPrintConfig old;
    for (const auto& [key, def] : Slic3rLegacy::print_config_def.options) {
        if (def.default_value && def.printer_technology != Slic3rLegacy::ptSLA) old.set_key_value(key, def.default_value->clone());
    }
    old.set_deserialize_strict("printer_technology", "FFF");
    const auto before = std::get<Domain::ConfigPackFDM>(Biz::convert_dynamic_print_config_to_new(old));
    const Domain::ConfigPackFDM now(1);
    json out;
    const auto old_boxes = boxes(before);
    const auto new_boxes = boxes(now);
    for (size_t i = 0; i < old_boxes.size(); ++i) {
        out[old_boxes[i].first] = json::object();
        for (const auto& item : old_boxes[i].second->items.all_items()) {
            const json was = item, is = new_boxes[i].second->items.opt(item.name());
            if (was != is) out[old_boxes[i].first][item.name()] = {{"2.x", was}, {"3.0", is}};
        }
    }
    return out;
}

template <typename Evaluated, typename Settings>
void write_profile(const json& job, Preset::PresetKind kind, Settings settings)
{
    // default_print and default_material, which 2.x kept by other names.
    for (const auto& [key, value] : job.at("set").items()) settings.items.opt(key).set(value.get<std::string>());

    Evaluated profile;
    profile.kind = kind;
    profile.root_id = job.at("id").get<std::string>();
    profile.id = profile.root_id + " values";
    profile.name = job.at("name").get<std::string>();
    profile.conditions = {job.at("condition").get<std::string>()};
    for (const auto& [key, value] : job.at("features").items()) profile.features[key] = value.get<bool>();

    std::set<std::string> keep;
    for (const auto& key : job.at("keys")) keep.insert(key.get<std::string>());
    for (const auto& [key, value] : job.at("set").items()) keep.insert(key);
    Biz::Preset::IO::KeySet omit;
    for (const auto* items : {&settings.items.all_items(), &settings.overrides.all_items()}) {
        for (const auto& item : *items) if (!keep.erase(item.name())) omit.insert(item.name());
    }
    if (!keep.empty()) throw std::runtime_error("no setting \"" + *keep.begin() + "\" in this kind of profile");

    profile.values = std::move(settings);
    const auto node = Biz::Preset::IO::transform_for_saving(profile, static_cast<const Evaluated*>(nullptr), omit);
    Biz::Preset::IO::save_transformed_preset_as_user(node, job.at("file").get<std::string>());
}

} // namespace

int main(int argc, char** argv)
{
    if (argc != 2 && argc != 3) {
        std::cerr << "usage: convert_legacy_settings <settings.ini> [<job.json>]\n";
        return 2;
    }
    try {
        const auto pack = std::get<Domain::ConfigPackFDM>(Biz::load_config_from_legacy_file(argv[1]));
        if (argc == 3) {
            const auto job = json::parse(std::ifstream(argv[2]));
            const auto kind = job.at("kind").get<std::string>();
            if (kind == "printer") {
                write_profile<Preset::EvaluatedPrinterPreset::Preset>(job, Preset::PresetKind::FdmPrinter, pack.printer);
            } else if (kind == "print") {
                write_profile<Preset::EvaluatedPrintPreset::Preset>(job, Preset::PresetKind::FdmPrint, pack.print);
            } else if (kind == "filament") {
                write_profile<Preset::EvaluatedMaterialPreset::Preset>(job, Preset::PresetKind::FdmMaterial, pack.filament.at(0));
            } else {
                throw std::runtime_error("no such kind: " + kind);
            }
        }
        std::cout << json{{"settings", all_settings(pack)}, {"changed_defaults", changed_defaults()}}.dump(1) << "\n";
    } catch (const std::exception& error) {
        std::cerr << "error: " << error.what() << "\n";
        return 1;
    }
}
