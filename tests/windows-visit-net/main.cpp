// Windows 串门网络层的实机测试：在一台 Windows 电脑上跑，旁边一台 Mac 开着 CoolCat 的「串门」，
// 互相看得见、互相敲门、收发消息。用法见同目录 README.md。
//
//   visit-net-test.exe [--name 名字] [--door open|closed|antisocial] [--host welcome|busy|answering]
//                      [--visit 对方名字或编号] [--letter 一句话] [--stay 秒] [--seconds 总秒数]
//
// 编译（MinGW）：
//   x86_64-w64-mingw32-g++ -std=c++17 -O2 -DUNICODE -D_UNICODE -D_WIN32_WINNT=0x0A00 -I.
//     tests/windows-visit-net/main.cpp -o visit-net-test.exe -static -lws2_32 -ldnsapi -liphlpapi -lshell32
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <windows.h>
#include <shellapi.h>
#include <algorithm>
#include <atomic>
#include <cstdio>
#include <memory>
#include <string>
#include <vector>
#include "../../windows/src/core/Core.hpp"
#include "../../windows/src/win/VisitNetwork.hpp"

using namespace coolcat;

namespace {

double elapsed() { return mediaTime(); }

/// Ctrl+C：别直接杀进程，退出循环让 VisitNetwork 析构时注销登记（Mac 那边马上看到你走了）
std::atomic<bool> quitRequested{false};

BOOL WINAPI onConsoleCtrl(DWORD) {
    quitRequested = true;
    return TRUE;
}

void say(const std::string& text) {
    std::printf("[%8.1f] %s\n", elapsed(), text.c_str());
    std::fflush(stdout);
}

std::string describe(const VisitMessage& m) {
    std::string text = VisitMessage::caseName(m.kind);
    switch (m.kind) {
    case VisitMessage::Kind::knock:
        text += "（" + m.profile.displayName() + "，协议 v" + std::to_string(m.version.value_or(1));
        if (m.letter) text += "，带话：" + *m.letter;
        if (m.image) text += "，附图 " + std::to_string(m.image->size()) + " 字节";
        text += "）";
        break;
    case VisitMessage::Kind::busy: text += "（" + m.reason.value_or("?") + "）"; break;
    case VisitMessage::Kind::happened: text += "（" + m.event + "）"; break;
    case VisitMessage::Kind::fought: text += m.won ? "（客人赢了）" : "（客人输了）"; break;
    case VisitMessage::Kind::bye: if (m.reply) text += "（回话：" + *m.reply + "）"; break;
    case VisitMessage::Kind::grab: text += "（" + m.profile.displayName() + " 放飞爪来抓猫）"; break;
    case VisitMessage::Kind::grabbed: text += "（抓到「" + m.profile.displayName() + "」）"; break;
    default: break;
    }
    return text;
}

/// 有人来串门：按 --host 回应，welcome 的话 10 秒后送客
struct Guest {
    std::shared_ptr<VisitLink> link;
    double welcomeAt = 0;
    double byeAt = 0;
};

/// 我们出门串门
struct Trip {
    std::shared_ptr<VisitLink> link;
    std::string host;
    double startedAt = 0;
    double enterAt = 0;
    double recallAt = 0;
    bool welcomed = false;
    bool answering = false;
};

}  // namespace

int main() {
    SetConsoleOutputCP(CP_UTF8);
    SetConsoleCtrlHandler(onConsoleCtrl, TRUE);

    std::string name = "Windows 测试猫";
    std::string doorText = "open";
    std::string hostMode = "welcome";
    std::string visitTarget;
    std::string letter;
    double stay = 15;
    double seconds = 0;
    int argc = 0;
    LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    for (int i = 1; argv && i + 1 < argc; i += 2) {
        const std::string key = visitnet::narrow(argv[i]);
        const std::string value = visitnet::narrow(argv[i + 1]);
        if (key == "--name") name = value;
        else if (key == "--door") doorText = value;
        else if (key == "--host") hostMode = value;
        else if (key == "--visit") visitTarget = value;
        else if (key == "--letter") letter = value;
        else if (key == "--stay") stay = std::atof(value.c_str());
        else if (key == "--seconds") seconds = std::atof(value.c_str());
        else say("不认识的参数：" + key);
    }
    if (argv) LocalFree(argv);
    const VisitDoorMode door = VisitDoorModeFromRaw(doorText).value_or(VisitDoorMode::open);

    CatProfile profile;
    profile.name = name;
    profile.breed = "Windows 测试";
    profile.coat = rawValue(CatCoatTheme::classicBlack);
    profile.eye = rawValue(EyeColorTheme::neonChartreuse);
    profile.accessory = rawValue(CatAccessory::scarf);

    VisitNetwork network;
    std::vector<Guest> guests;
    std::unique_ptr<Trip> trip;
    bool visited = false;

    network.onStatusChanged = [](const std::optional<std::string>& problem) {
        say(problem ? "⚠️ " + *problem : "✅ 一切正常，在找同事");
    };
    network.onPeersChanged = [](const std::vector<VisitNetwork::Peer>& peers) {
        say("同事列表（" + std::to_string(peers.size()) + " 位）：");
        for (const auto& p : peers) {
            std::printf("           · %s  id=%s  v%d  门=%s%s%s  %s\n", p.name.c_str(), p.id.c_str(), p.version,
                        rawValue(p.door), p.canVisit() ? "" : "（去不了）", p.acceptsLetterImages() ? "  可附图" : "",
                        p.endpoint.description().c_str());
        }
        std::fflush(stdout);
    };
    network.onIncoming = [&](std::shared_ptr<VisitLink> incoming) {
        say("有人连进来了：" + incoming->remoteDescription());
        guests.push_back(Guest{incoming});
        std::weak_ptr<VisitLink> weak = incoming;
        incoming->onMessage = [&, weak](const VisitMessage& message) {
            auto link = weak.lock();
            if (!link) return;
            say("  ← 客人：" + describe(message));
            if (message.kind != VisitMessage::Kind::knock) return;
            if (message.letter) link->send(VisitMessage::read());
            for (auto& guest : guests) {
                if (guest.link != link) continue;
                if (hostMode == "busy") {
                    say("  → busy(closed)，发完就关");
                    link->send(VisitMessage::busy(std::string(rawValue(VisitBusyReason::closed))), true);
                } else if (hostMode == "answering") {
                    say("  → answering，5 秒后开门");
                    link->send(VisitMessage::answering());
                    guest.welcomeAt = elapsed() + 5;
                } else {
                    guest.welcomeAt = elapsed();
                }
            }
        };
        incoming->onClose = [] { say("  客人的连接断了"); };
        incoming->start();
    };

    network.start(name, door);
    say("我叫「" + name + "」，编号 " + network.myID + "，门 " + rawValue(door) + "，监听端口 " +
        std::to_string(network.listeningPort()) + "（实例名 CoolCat-" + network.myID + "._coolcat._tcp.local）");

    const double endAt = seconds > 0 ? elapsed() + seconds : 0;
    while (!quitRequested && (endAt == 0 || elapsed() < endAt)) {
        network.pump();
        const double t = elapsed();

        // 主人这边：到点开门、到点送客
        for (auto& guest : guests) {
            if (guest.welcomeAt > 0 && t >= guest.welcomeAt) {
                guest.welcomeAt = 0;
                say("  → welcome，10 秒后送客");
                guest.link->send(VisitMessage::welcome());
                guest.byeAt = t + 10;
            }
            if (guest.byeAt > 0 && t >= guest.byeAt) {
                guest.byeAt = 0;
                say("  → bye（带回话），发完就关");
                guest.link->send(VisitMessage::bye(std::string("Windows 这边收到啦")), true);
            }
        }
        guests.erase(std::remove_if(guests.begin(), guests.end(), [](const Guest& g) { return g.link->isClosed(); }),
                     guests.end());

        // 客人这边：看见要找的同事就去敲门
        if (!visitTarget.empty() && !visited) {
            for (const auto& peer : network.peers()) {
                if (peer.name != visitTarget && peer.id != visitTarget) continue;
                visited = true;
                trip = std::make_unique<Trip>();
                trip->host = peer.name;
                trip->startedAt = t;
                trip->link = network.connect(peer);
                say("去「" + peer.name + "」家敲门：" + peer.endpoint.description());
                Trip* current = trip.get();
                trip->link->onMessage = [current, stay](const VisitMessage& message) {
                    say("  ← 主人：" + describe(message));
                    if (message.kind == VisitMessage::Kind::welcome && !current->welcomed) {
                        current->welcomed = true;
                        current->enterAt = elapsed() + 3;
                        current->recallAt = elapsed() + 3 + stay;
                    } else if (message.kind == VisitMessage::Kind::answering) {
                        current->answering = true;
                    }
                };
                trip->link->onClose = [current] { say("  去「" + current->host + "」家的连接断了"); };
                std::optional<std::string> note = letter.empty() ? std::nullopt : std::optional<std::string>(letter);
                std::optional<std::string> style = note ? std::optional<std::string>("envelope") : std::nullopt;
                trip->link->send(VisitMessage::knock(profile, VisitService::protocolVersion, note, style));
                break;
            }
        }
        if (trip && !trip->link->isClosed()) {
            if (trip->enterAt > 0 && t >= trip->enterAt) {
                trip->enterAt = 0;
                say("  → enter（猫走到对方屏幕上了）");
                trip->link->send(VisitMessage::enter());
            }
            if (trip->recallAt > 0 && t >= trip->recallAt) {
                trip->recallAt = 0;
                say("  → recall，发完就关");
                trip->link->send(VisitMessage::recall(), true);
            }
            // 和 App 一样：没开门就放弃（对方在问主人时多等一会儿）
            const double patience = trip->answering ? 40 : 12;
            if (!trip->welcomed && t - trip->startedAt > patience) {
                say("  没人开门，放弃");
                trip->link->close();
            }
        }
        Sleep(30);
    }
    say("退出（注销登记、关连接）");
    return 0;
}
