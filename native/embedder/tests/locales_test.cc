#include <cstdlib>
#include <iostream>
#include <map>
#include <string>

#include "locales.h"

namespace {

using switch_launcher::embedder::Locale;
using switch_launcher::embedder::preferredLocales;

std::vector<Locale> from(const std::map<std::string, std::string>& env) {
  return preferredLocales([&env](const char* name) -> const char* {
    const auto it = env.find(name);
    return it == env.end() ? nullptr : it->second.c_str();
  });
}

void expect(const std::map<std::string, std::string>& env,
            const std::vector<Locale>& wanted,
            const char* what) {
  if (from(env) != wanted) {
    std::cerr << "FAILED: " << what << '\n';
    std::exit(1);
  }
}

}  // namespace

int main() {
  expect({{"LANG", "fr_FR.UTF-8"}}, {{"fr", "FR"}}, "LANG with codeset");
  expect({{"LANG", "ca_ES@valencia"}}, {{"ca", "ES"}}, "modifier dropped");
  expect({{"LANG", "eo"}}, {{"eo", ""}}, "language alone");
  expect({{"LANGUAGE", "fr_CH:de"}, {"LANG", "en_US.UTF-8"}},
         {{"fr", "CH"}, {"de", ""}}, "LANGUAGE is a list and wins");
  expect({{"LC_ALL", "de_DE"}, {"LC_MESSAGES", "es_ES"}, {"LANG", "fr_FR"}},
         {{"de", "DE"}}, "LC_ALL wins over LC_MESSAGES and LANG");
  expect({{"LC_MESSAGES", "es_ES"}, {"LANG", "fr_FR"}}, {{"es", "ES"}},
         "LC_MESSAGES wins over LANG");
  expect({{"LANGUAGE", ""}, {"LANG", "fr_FR"}}, {{"fr", "FR"}},
         "an empty variable is unset");
  expect({{"LANG", "C.UTF-8"}}, {}, "C");
  expect({{"LANG", "POSIX"}}, {}, "POSIX");
  expect({}, {}, "nothing set");
  std::cout << "locales_test: all passed\n";
  return 0;
}
