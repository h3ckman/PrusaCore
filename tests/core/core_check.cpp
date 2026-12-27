// SPDX-License-Identifier: AGPL-3.0-only
//
// What a program needs from the slicing core: read the profiles, choose a printer, a print
// setting and a filament, and slice.
//
//   core_check list <presets folder>
//   core_check settings <presets folder> <printer> [<print setting> [<filament>]]
//   core_check slice <presets folder> <printer> <print setting> <filament> <file.gcode>
//   core_check fail
//
// "fail" makes one of the core's own checks fail, and prints what the program's handler gets.
// Names are the ones that "list" and "settings" print. Exits with 1 on any error.
#include "Slic3r/App/DisplayStrings.hpp"
#include "Slic3r/Assert.hpp"
#include "Slic3r/Biz/Algorithms/Bed.hpp"
#include "Slic3r/Biz/Algorithms/Model.hpp"
#include "Slic3r/Biz/Algorithms/ModelObject.hpp"
#include "Slic3r/Biz/Algorithms/TriangleMesh.hpp"
#include "Slic3r/Biz/Config/ConfigLegacy.hpp"
#include "Slic3r/Biz/Config/ConfigSerialize.hpp"
#include "Slic3r/Biz/Preset/HwConfigEvaluator.hpp"
#include "Slic3r/Biz/Preset/IO/BundleLoader.hpp"
#include "Slic3r/Biz/Preset/PresetEvaluator.hpp"
#include "Slic3r/Domain/Bed.hpp"
#include "Slic3r/Domain/BedInstance.hpp"
#include "Slic3r/Domain/ConfigBoxesFDM.hpp"
#include "Slic3r/Domain/Model.hpp"
#include "Slic3r/Domain/ModelInstance.hpp"
#include "Slic3r/Domain/ModelObject.hpp"
#include "Slic3r/Domain/Preset/SelectedPreset.hpp"
#include "Slic3r/Domain/Project.hpp"
#include "libslic3r/InitPrint.hpp"

#include <cstdio>
#include <fstream>
#include <regex>
#include <set>
#include <spdlog/spdlog.h>

using namespace Slic3r;
namespace Preset = Domain::Preset;
namespace Slicing = Biz::Slicing;

namespace {

struct Printer
{
    const Preset::VendorBundle* vendor;
    Preset::HwPrinterConfig hardware;
};

// One entry for each filament printer and nozzle that fits it: one tool, no filament changer.
std::vector<Printer> all_printers(const Preset::Bundle& bundle)
{
    const Biz::Preset::HwConfigEvaluator evaluator;
    std::vector<Printer> printers;
    for (const auto& [id, vendor] : bundle.vendor_bundles) {
        const auto& data = vendor.vendor_data;
        std::set<std::string> done;
        for (const auto& entry : data.printer_configs) {
            const auto config = evaluator.create_printer_config(entry, data);
            if (config.technology != Domain::PrinterTechnology::FFF || config.tool_count != 1 || !config.feeders.empty()
                || !done.insert(config.printer_id).second) {
                continue;
            }
            const auto& tools = data.defs.at(config.technology).tools;
            for (auto tool = evaluator.iterate_tools(config, tools); tool != std::end(tool); ++tool) {
                Printer printer{&vendor, config};
                printer.hardware.tools = {Biz::Preset::from_def(data, *tool)};
                printer.hardware.name = Preset::suggest_name(printer.hardware, data, false);
                printers.push_back(std::move(printer));
            }
        }
    }
    return printers;
}

template <typename Presets>
const auto& named(const Presets& presets, const std::string& name, const char* what)
{
    for (const auto& entry : presets) {
        if (entry.preset.short_name() == name) return entry;
    }
    std::string known;
    for (const auto& entry : presets) known += "\n  " + std::string(entry.preset.short_name());
    throw std::runtime_error("no " + std::string(what) + " \"" + name + "\". There are:" + known);
}

Preset::SelectedPreset select(
    const Printer& printer,
    const Preset::EvaluatedPrinterPreset& evaluated,
    const Preset::EvaluatedPrintPreset& print,
    const Preset::EvaluatedMaterialPreset& filament
)
{
    Preset::SelectedPreset selected{
        .hw_config = printer.hardware,
        .printer = evaluated.preset,
        .print = print.preset,
        .materials = {filament.preset},
        .material_matdb_uuids = Preset::MatDbUuids(1),
        .macro_overrides = Domain::MacroOverridesMapFDM{},
    };
    if (print.tools.empty() || print.tools.front().empty()) throw std::runtime_error("no tool profile fits this print setting");
    selected.tools.push_back(print.tools.front().front().preset);
    auto& material = selected.hw_config.materials[Preset::MaterialIterator::from_slot_index(selected.hw_config, 0).address()];
    Preset::override_features(material.features, filament.preset.features);
    material.id = filament.preset.id;
    material.type = std::get<Domain::FilamentSettings>(filament.preset.values).items.opt("filament_type").get<std::string>();
    return selected;
}

void print_settings(const char* title, const Domain::ConfigBox& box)
{
    const auto line = [](const Domain::ConfigItem& item, const char* mark) {
        const auto value = Biz::value_as_string(item);
        std::string text;
        if (const auto* one = std::get_if<std::string>(&value)) text = *one;
        else for (const auto& each : std::get<std::vector<std::string>>(value)) text += (text.empty() ? "" : ", ") + each;
        for (size_t at = 0; (at = text.find('\n', at)) != std::string::npos; at += 2) text.replace(at, 1, "\\n");
        std::printf("%s%s = %s\n", mark, item.name().c_str(), text.c_str());
    };
    std::printf("[%s]\n", title);
    for (const auto& item : box.items.all_items()) line(item, "");
    for (const Domain::ConfigItem& item : box.overrides.overridden_items()) line(item, "override ");
}

// Keeps the result. A program would also pass on the progress.
class Callbacks : public Slicing::IProcessCallbacks
{
public:
    std::optional<Slicing::FDMResult> result;

    void on_fdm_result(Slicing::FDMResult&& value, Domain::SlicingId) override { result = std::move(value); }
    void on_sla_result(const Domain::SlicingId&, Slicing::SLAResult&&) override {}
    void on_sla_object(const Domain::SlicingId&, Slicing::Sla::Object&&) override {}
    void on_status(const Slicing::StatusUpdate, Domain::SlicingId) override {}
    void on_wipe_tower_geometry(Slicing::OptWipeTowerGeometry&&, Domain::SlicingId) override {}
    void on_generated_support_points(Slicing::GeneratedSupportPointsSnapshot&&, Domain::SlicingId) override {}
    Slicing::StatusCode get_status(const Domain::SlicingId) const override { return Slicing::StatusCode::Modified; }
};

class NoPictures : public Slicing::IThumbnailImageGenerator
{
public:
    std::future<Slicing::ThumbnailImageResults> enqueue_thumbnail_requests(const Slicing::ThumbnailImageRequests&) override
    {
        std::promise<Slicing::ThumbnailImageResults> none;
        none.set_value({});
        return none.get_future();
    }
    void handle_enqueued_requests() override {}
};

void slice_cube(const Preset::SelectedPreset& selected, const std::string& path)
{
    const auto config = selected.config();
    const auto metadata = selected.metadata();
    const auto& printer = std::get<Domain::PrinterSettings>(selected.printer.values);

    const auto outline = printer.items.opt("bed_shape").get<Domain::Vec2ds>();
    const auto bed = Domain::Bed::create({
        .type = Biz::Algorithms::Bed::detect_bed_type_from_contour(outline),
        .contour = outline,
        .contour_mesh = Biz::Algorithms::Bed::bed_contour_as_its(outline),
        .max_print_height = float(printer.items.opt("max_print_height").get<double>()),
    });

    Domain::Model model;
    auto* object = Biz::Algorithms::Model::add_object(&model, "cube", "", Biz::Algorithms::TriangleMesh::make_cube(20, 20, 20));
    Biz::Algorithms::ModelObject::center_around_origin(*object);
    auto* instance = object->add_instance();
    instance->set_offset(Domain::Vec3d(bed.center().x(), bed.center().y(), 0));
    Biz::Algorithms::ModelObject::ensure_on_bed(*object);
    Domain::BedInstance plate(bed);
    plate.model_instances.push_back(instance);

    const Domain::SlicingId id{1, 1};
    Callbacks callbacks;
    const auto print = Slicing::init_print(selected.hw_config.technology, callbacks, id);
    print->append_warning_callback = [](const Slicing::Warning& warning) {
        std::printf("warning: %s\n", App::to_display_string(warning, Domain::Project{}).c_str());
    };

    const auto updated = print->update(model, config, plate, metadata, [&](const auto&) {
        return Slicing::SerializedConfig{.json = "{}", .ini = Biz::serialize_as_legacy_config(config, selected.hw_config)};
    });
    // update() returns its errors, and slice() doesn't look at them.
    if (const auto* invalid = std::get_if<Slicing::ApplyStatus::InvalidData>(&updated.status)) {
        std::string text = "the settings can't be sliced:";
        for (const auto& error : invalid->errors) text += " " + App::to_display_string(error.code);
        throw std::runtime_error(text);
    }
    if (std::holds_alternative<Slicing::ApplyStatus::Empty>(updated.status)) throw std::runtime_error("nothing to slice");

    NoPictures pictures;
    try {
        print->slice(id, pictures, std::nullopt);
    } catch (const Slicing::Exception& error) {
        throw std::runtime_error("slicing failed: " + App::to_display_string(error.error().code));
    }
    if (!callbacks.result) throw std::runtime_error("slicing gave no result");

    const std::string& gcode = callbacks.result->const_gcode()->str();
    std::ofstream file(path, std::ios::binary);
    file << gcode;
    file.close();
    if (!file) throw std::runtime_error("can't write " + path);
    std::printf("%s: %zu bytes, %zu lines\n", path.c_str(), gcode.size(), callbacks.result->const_gcode()->size());
}

// A failed check inside the core ends the program, unless the program's own handler does something
// else. That handler gets a message with the check, its values and a trace.
int fail_a_check()
{
    const ScopedAssertHandler scope([](const libassert::assertion_info& info) {
        handle_assert(info, "", [](const std::string& message) { throw std::runtime_error(message); });
    });
    spdlog::set_level(spdlog::level::off);
    try {
        Domain::PrinterSettings().items.opt("no_such_setting");
    } catch (const std::runtime_error& failed) {
        // Without the colors for a terminal.
        const std::string message = std::regex_replace(failed.what(), std::regex("\x1b\\[[0-9;]*m"), "");
        std::printf("the handler got: %s\n", message.c_str());
        const auto has = [&](const char* part) { return message.find(part) != std::string::npos; };
        return has("Option not found") && has("no_such_setting") && has("Config.cpp") && has("ConfigItems::opt") ? 0 : 1;
    }
    throw std::runtime_error("the check didn't reach the handler");
}

int run(const std::vector<std::string>& args)
{
    if (args == std::vector<std::string>{"fail"}) return fail_a_check();
    const std::string command = args.empty() ? "" : args[0];
    const bool list = command == "list" && args.size() == 2;
    const bool settings = command == "settings" && args.size() >= 3 && args.size() <= 5;
    const bool slice = command == "slice" && args.size() == 6;
    if (!list && !settings && !slice) {
        std::fprintf(stderr, "usage: core_check list <presets>\n"
            "       core_check settings <presets> <printer> [<print setting> [<filament>]]\n"
            "       core_check slice <presets> <printer> <print setting> <filament> <file.gcode>\n"
            "       core_check fail\n");
        return 2;
    }

    Biz::Preset::IO::BundlePaths paths;
    paths.app_bundle_path = args[1];
    const auto bundle = Biz::Preset::IO::load_bundle(paths);
    const auto printers = all_printers(bundle);

    if (list) {
        std::set<std::string> models;
        for (const auto& printer : printers) {
            models.insert(printer.hardware.printer_id);
            std::printf("%s\n", printer.hardware.name.c_str());
        }
        std::printf("%zu printers, %zu with their nozzles, from %zu vendors\n", models.size(), printers.size(), bundle.vendor_bundles.size());
        // Proves that the sentences are linked in.
        std::printf("an error reads: %s\n", App::to_display_string(Slicing::ErrorCode::ObjectExceedsHeight).c_str());
        return printers.empty() ? 1 : 0;
    }

    const auto printer = std::ranges::find_if(printers, [&](const auto& each) { return each.hardware.name == args[2]; });
    if (printer == printers.end()) throw std::runtime_error("no printer \"" + args[2] + "\"; \"list\" names them all");
    const Biz::Preset::PresetEvaluator evaluator(printer->vendor->presets, printer->vendor->vendor_data.info);
    const auto evaluated = evaluator.evaluate(printer->hardware);
    if (evaluated.empty()) throw std::runtime_error("no profile fits this printer");
    const auto& profile = evaluated.front();

    if (args.size() == 3) {
        for (const auto& print : profile.prints) {
            std::printf("%s: %zu filaments\n", std::string(print.preset.short_name()).c_str(),
                print.materials.empty() ? size_t(0) : print.materials.front().size());
        }
        std::printf("%zu print settings\n", profile.prints.size());
        return profile.prints.empty() ? 1 : 0;
    }

    const auto& print = named(profile.prints, args[3], "print setting");
    if (print.materials.empty()) throw std::runtime_error("no filament fits this print setting");
    if (args.size() == 4) {
        for (const auto& filament : print.materials.front()) std::printf("%s\n", std::string(filament.preset.short_name()).c_str());
        std::printf("%zu filaments\n", print.materials.front().size());
        return 0;
    }

    const auto selected = select(*printer, profile, print, named(print.materials.front(), args[4], "filament"));
    if (settings) {
        print_settings("printer", selected.printer.config_box());
        print_settings("print", selected.print.config_box());
        print_settings("tool", selected.tools.front().config_box());
        print_settings("filament", selected.materials.front().config_box());
        return 0;
    }
    slice_cube(selected, args[5]);
    return 0;
}

} // namespace

int main(int argc, char** argv)
{
    spdlog::set_level(spdlog::level::warn);
    try {
        return run({argv + 1, argv + argc});
    } catch (const std::exception& error) {
        std::fprintf(stderr, "error: %s\n", error.what());
        return 1;
    }
}
