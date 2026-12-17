#pragma once
#include <stdint.h>
#include <string.h>

// One active ranked match per player. Commands and polls may describe the same
// transition in either order. Keep the signature even after the animation ends.
typedef enum { CCGloveIdle, CCGloveSend, CCGloveReceive, CCGloveBump } CCGloveKind;
typedef struct {
    char match[33]; // battle.php uses 16 random bytes encoded as hex
    int64_t owner;
    CCGloveKind kind;
    double start, duration;
    int active, offer;
} CCGloveCue;

static inline void ccGloveObserve(CCGloveCue *cue, int64_t owner, const char *id,
                                  const char *phase, int side, double remaining, double now) {
    if (side<0 || side>1 || owner<=0 || !*id || strlen(id)>=sizeof(cue->match)) return;
    CCGloveKind kind;
    double duration;
    if (!strcmp(phase,"invite") && remaining>0) {
        kind=side==0 ? CCGloveSend : CCGloveReceive;
        duration=side==0 ? .69 : .64;
    } else if (!strcmp(phase,"sealed") || (!strcmp(phase,"done") && remaining>0)) {
        // Without spectators accept goes directly to done, with a short lead before playAt.
        kind=CCGloveBump;
        duration=(!strcmp(phase,"done") && remaining<1.16) ? remaining : 1.16;
    } else return;
    if (cue->owner==owner && !strcmp(cue->match,id) &&
        (cue->kind==kind || cue->kind==CCGloveBump)) return;
    // An earlier result can remain in the snapshot alongside a new invitation.
    if (cue->owner==owner && cue->active && strcmp(cue->match,id) && !strcmp(phase,"done")) return;
    memcpy(cue->match,id,strlen(id)+1);
    cue->owner=owner;
    cue->kind=kind;
    // Leave a clean beat after the panel closes, even for a synchronous ACK.
    const double pause=kind==CCGloveBump ? (duration<.5 ? duration*.16 : .08) : 0;
    cue->start=now+pause;
    cue->duration=duration-pause;
    cue->active=1;
    cue->offer=kind==CCGloveReceive;
}

// Stop immediately on withdrawal, sign-out, meeting mode or disabling effects.
// Consume the prompt once, even if the user is busy with another panel.
static inline double ccGloveStep(CCGloveCue *cue, double now, int64_t owner,
                                const char *invite, int enabled, int *openInvite) {
    *openInvite=0;
    if (!cue->active) return -1;
    const double t=(now-cue->start)/cue->duration;
    if (!enabled || owner!=cue->owner ||
        (cue->kind==CCGloveReceive && strcmp(cue->match,invite))) {
        cue->active=0;
        return -1;
    }
    if (t>=1) {
        cue->active=0;
        // Do not pop a stale card after waking up from sleep.
        *openInvite=cue->offer && now-cue->start<2;
        cue->offer=0;
        return -1;
    }
    return t<0 ? -1 : t;
}
