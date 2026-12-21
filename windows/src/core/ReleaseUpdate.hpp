#pragma once
#include "Json.hpp"

namespace coolcat {
struct ReleaseUpdate {
    std::string tag, path, sha256;
    int size = 0;

    static std::optional<ReleaseUpdate> parse(std::string_view body) {
        auto doc = Json::parse(body);
        auto text = [](const Json& obj, const char* name) -> std::string {
            auto v = obj.find(name);
            return v && v->asString() ? *v->asString() : "";
        };
        if (!doc) return {};
        for (auto field : {"draft", "prerelease"}) {
            auto v = doc->find(field);
            if (!v || v->asBool().value_or(true)) return {};
        }
        auto tag = text(*doc, "tag_name");
        if (tag.empty() || tag.front() != 'v') return {};
        int dots = 0, digits = 0;
        for (size_t i = 1; i < tag.size(); ++i) {
            char c = tag[i];
            if (c == '.' && digits) { ++dots; digits = 0; }
            else if (c < '0' || c > '9' || ++digits > 6) return {};
        }
        if (dots != 2 || !digits) return {};
        const auto name = "CoolCat-" + tag.substr(1) + "-Windows-x64.zip";
        const auto path = "/frankorbit/CoolCat/releases/download/" + tag + "/" + name;
        auto list = doc->find("assets");
        if (!list || !list->asArray()) return {};
        std::optional<ReleaseUpdate> answer;
        for (const auto& asset : *list->asArray()) {
            if (text(asset, "name") != name) continue;
            auto digest = text(asset, "digest");
            auto bytes = asset.find("size");
            int size = bytes ? bytes->asInt().value_or(0) : 0;
            if (answer || text(asset,"state") != "uploaded" || size < 50000 || size > 536870912 ||
                text(asset,"browser_download_url") != "https://github.com" + path ||
                digest.size() != 71 || digest.substr(0,7) != "sha256:" ||
                digest.find_first_not_of("0123456789abcdef",7) != std::string::npos) return {};
            answer = ReleaseUpdate{tag, path, digest.substr(7), size};
        }
        return answer;
    }
};
} // namespace coolcat
