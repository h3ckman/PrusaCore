// SPDX-License-Identifier: AGPL-3.0-only
//
// The functions that PrusaSlicer translates its texts with, for a build without translations:
// each returns the English text it was given.
#include "Slic3r/Biz/I18N.hpp"

namespace Slic3r::Biz {

std::string _u8(const std::string& s)
{
    return s;
}

std::string _ctx_u8(const std::string& s, const std::string&)
{
    return s;
}

std::string _L_PLURAL_u8(const std::string& single, const std::string& plural, int n)
{
    return n == 1 ? single : plural;
}

} // namespace Slic3r::Biz
