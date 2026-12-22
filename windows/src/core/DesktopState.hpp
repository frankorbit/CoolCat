#pragma once
#include "Platform.hpp"

namespace coolcat {
class DailyKeys {
    DefaultsStore& prefs;
    std::string day;
    int count=0;
public:
    DailyKeys(DefaultsStore& defaults,const std::string& today):prefs(defaults) {
        day=prefs.string("CoolCat.StatsDay").value_or("");
        count=int(prefs.number("CoolCat.TodayKeys").value_or(0));
        total(today);
    }
    void save() {
        prefs.setNumber("CoolCat.TodayKeys",count);
        prefs.setString("CoolCat.StatsDay",day);
    }
    int total(const std::string& today) {
        if (today!=day) {
            day=today;
            count=0;
            save();
        }
        return count;
    }
    void pressed(const std::string& today) {
        total(today);
        if (++count%10==0) save();
    }
};

// MeetingMonitor.swift: ignore short activations and gaps during device switches.
struct MeetingSignal {
    bool candidate=false,active=false;
    double since=0;
    bool update(bool input,double now,double enter,double leave) {
        if (candidate!=input) { candidate=input; since=now; }
        if (candidate==active || now-since<(input?enter:leave)) return false;
        active=candidate;
        return true;
    }
};
}
