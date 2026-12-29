#pragma once

#include <functional>
#include <optional>
#include <variant>
#include <vector>
#include "Slic3r/Domain/BedInstance.hpp"
#include "Slic3r/Domain/ConfigPack.hpp"
#include "Slic3r/Domain/Model.hpp"
#include "Slic3r/Domain/Preset/SelectedPreset.hpp"
#include "jthread/JThread.hpp"
#include "libslic3r/IThumbnailImageGenerator.hpp"
#include "libslic3r/PrintSteps.hpp"
#include "libslic3r/SlicingStatus.hpp"
#include "Slic3r/Domain/PrintStatistics.hpp"
#include "Slic3r/Domain/SLA/PrintStatistics.hpp"
#include "Slic3r/Domain/SlicingId.hpp"
#include "libslic3r/SerializedConfig.hpp"

namespace Slic3r::Biz::Slicing {

namespace ApplyStatus {
struct Unchanged
{};

struct Empty
{};

struct Changed
{
    std::vector<Warning> warrnings;
};

struct InvalidData
{
    std::vector<Error> errors;
};

using Status = std::variant<InvalidData, Unchanged, Changed, Empty>;
} // namespace ApplyStatus

using PrintObjectStep = std::variant<FDMPrintObjectStep, SLAPrintObjectStep>;

// Restricts the slicing to the single model object and stops the slicing
// after the given print object step is finished.
struct SliceUntilStep
{
    PrintObjectStep step;
    Domain::ObjectID model_object_id;

    bool operator==(const SliceUntilStep&) const = default;
};

struct UpdateResult
{
    ApplyStatus::Status status;
    std::vector<unsigned> extruder_candidates;
    Domain::EffectiveValues effective_values;
};

class IPrint
{
public:
    using UniversalPrintStatistics =
        std::variant<Domain::PrintStatistics, Domain::SLA::PrintStatistics>;
    using MetadataSerializeFn = std::function<SerializedConfig(const UniversalPrintStatistics&)>;

    virtual UpdateResult update(
        Domain::Model& model,
        const Domain::ConfigPack& config,
        const Domain::BedInstance& bed,
        const Domain::Preset::SelectedPresetMetadata& metadata,
        const MetadataSerializeFn& serializer) = 0;

    virtual void slice(
        Domain::SlicingId,
        Slicing::IThumbnailImageGenerator&,
        std::optional<SliceUntilStep> slice_until_step
    )                          = 0;
    virtual bool empty() const = 0;
    virtual ~IPrint()          = default;

    JThread::StopToken stop_token;
    std::function<void(Biz::Slicing::Progress)> progress_callback{[](Biz::Slicing::Progress) {}};
    std::function<void(Biz::Slicing::Warning)> append_warning_callback{
        [](Biz::Slicing::Warning) {}};
    /**
     * @brief Whether slice() reports a preview of the toolpaths before it generates the G-code.
     *
     * FDM only. If true, slice() calls IProcessCallbacks::on_fdm_result twice: with the preview,
     * which has moves but no G-code, and then with the G-code. If false, the preview isn't
     * generated and slice() reports only the G-code. The G-code is the same either way.
     * Set it before slice().
     */
    bool preview_before_gcode{true};
};

struct ValidationResult
{
    std::vector<Biz::Slicing::Error> errors;
    std::vector<Biz::Slicing::Warning> warnings;
};
} // namespace Slic3r::Biz::Slicing
