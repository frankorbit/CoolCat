#include <iostream>
#include <fstream>
#include <cassert>
#include "../../windows/src/core/ReleaseUpdate.hpp"
int main(int argc, char** argv) {
    assert(argc == 3);
    std::ifstream input(argv[1]);
    std::string body{std::istreambuf_iterator<char>(input), {}};
    auto update = coolcat::ReleaseUpdate::parse(body);
    assert(bool(update) == (std::string(argv[2]) == "ok"));
    if (update) std::cout << update->tag << " " << update->sha256 << "\n";
}
