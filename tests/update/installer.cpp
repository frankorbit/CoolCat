#define NOMINMAX
#include <windows.h>
#include <fstream>
#include <filesystem>
#include "../../windows/src/win/ReleaseInstaller.hpp"
int main(int argc, char **argv) {
    if (argc == 1) {
        std::ofstream("restored.txt") << "rollback";
        return 0;
    }
    coolcat::ReleaseUpdate release{"v1.2.8", "", argv[1], 0};
    return coolcat::launchReleaseInstaller(std::filesystem::absolute("stage").wstring(), release) ? 0 : 1;
}
