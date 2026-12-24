#include "locales.h"

#include <string_view>

namespace switch_launcher::embedder {
namespace {

// language[_COUNTRY][.codeset][@modifier]
Locale parseLocale(std::string_view name) {
  name = name.substr(0, name.find_first_of(".@"));
  const size_t underscore = name.find('_');
  Locale locale{.language = std::string(name.substr(0, underscore)),
                .country = {}};
  if (underscore != std::string_view::npos) {
    locale.country = name.substr(underscore + 1);
  }
  return locale;
}

}  // namespace

std::vector<Locale> preferredLocales(
    const std::function<const char*(const char*)>& getenv) {
  std::string_view value;
  for (const char* name : {"LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"}) {
    const char* set = getenv(name);
    if (set != nullptr && set[0] != '\0') {
      value = set;
      break;
    }
  }

  std::vector<Locale> locales;
  while (!value.empty()) {
    const size_t colon = value.find(':');
    const Locale locale = parseLocale(value.substr(0, colon));
    if (!locale.language.empty() && locale.language != "C" &&
        locale.language != "POSIX") {
      locales.push_back(locale);
    }
    value.remove_prefix(colon == std::string_view::npos ? value.size()
                                                        : colon + 1);
  }
  return locales;
}

}  // namespace switch_launcher::embedder
