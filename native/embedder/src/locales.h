#pragma once

#include <functional>
#include <string>
#include <vector>

namespace switch_launcher::embedder {

struct Locale {
  std::string language;
  std::string country;  // Empty when the name has none.

  bool operator==(const Locale&) const = default;
};

// The user's preferred languages, best first, from the variables gettext reads:
// LANGUAGE, else LC_ALL, else LC_MESSAGES, else LANG. Empty for C or POSIX.
// `getenv` returns null for an unset variable.
std::vector<Locale> preferredLocales(
    const std::function<const char*(const char*)>& getenv);

}  // namespace switch_launcher::embedder
