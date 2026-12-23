#include "audio.h"

#include <SDL.h>

#include <algorithm>
#include <cmath>

namespace audio {
namespace {

constexpr int kRate = 44100;
SDL_AudioDeviceID g_dev = 0;
bool g_tried = false;

std::vector<int16_t> g_wave;
size_t g_wavePos = 0;
bool g_waveLoop = false;

std::vector<Tone> g_tones;
size_t g_toneAt = 0;
double g_toneLeft = 0, g_tonePhase = 0;

// ---- MIDI: two-operator FM voices, as a Sound Blaster's chip made them ----

struct Patch { float ratio, index, attack, decay, sustain, release; };
// one per General MIDI family of eight programs
constexpr Patch kPatches[16] = {
    {1, 1.6f, .003f, 1.2f, .15f, .25f}, {4, 1.2f, .002f, .8f, .05f, .3f},  {1, .8f, .01f, .3f, .8f, .08f},
    {2, 1.1f, .004f, .9f, .2f, .15f},   {1, 1.4f, .004f, .6f, .35f, .1f},  {1, .9f, .06f, .4f, .8f, .25f},
    {1, .7f, .08f, .4f, .8f, .3f},      {1, 1.8f, .03f, .25f, .75f, .12f}, {2, 1.3f, .03f, .3f, .7f, .1f},
    {1, .4f, .04f, .3f, .85f, .1f},     {2, 1.5f, .01f, .3f, .7f, .12f},   {1, .8f, .15f, .5f, .8f, .5f},
    {3, 1.2f, .05f, .8f, .5f, .5f},     {3, 1.6f, .003f, .5f, .1f, .2f},   {5, 2.2f, .002f, .4f, .05f, .2f},
    {7, 3.0f, .01f, .6f, .3f, .4f}};

struct Voice {
    bool on = false, held = false, drum = false;
    int ch = 0, note = 0;
    float vel = 0, env = 0, t = 0, relFrom = 0, relT = 0;
    double pc = 0, pm = 0;
    Patch p{};
};
struct Channel { int program = 0; float volume = .8f, expression = 1, bend = 0; };

std::vector<MidiEvent> g_midi;
size_t g_midiAt = 0;
double g_midiTime = 0;
bool g_midiOn = false;
Voice g_voices[32];
Channel g_ch[16];
uint32_t g_noise = 1;

float envelope(const Voice& v) {
    if (v.t < v.p.attack) return v.t / v.p.attack;
    const float d = (v.t - v.p.attack) / v.p.decay;
    return v.p.sustain + (1 - v.p.sustain) * std::exp(-3 * d);
}
void midiEvent(const MidiEvent& e) {
    const int ch = e.status & 15, kind = e.status >> 4;
    auto& c = g_ch[ch];
    if (kind == 12) c.program = e.a;
    else if (kind == 14) c.bend = ((e.b << 7 | e.a) - 8192) / 8192.0f * 2;
    else if (kind == 11) {
        if (e.a == 7) c.volume = e.b / 127.0f;
        else if (e.a == 11) c.expression = e.b / 127.0f;
        else if (e.a == 120 || e.a == 123)
            for (auto& v : g_voices) if (v.ch == ch) v.held = false;
    } else if (kind == 8 || (kind == 9 && e.b == 0)) {
        for (auto& v : g_voices)
            if (v.on && v.held && v.ch == ch && v.note == e.a) { v.held = false; v.relFrom = v.env; v.relT = 0; }
    } else if (kind == 9) {
        Voice* best = &g_voices[0];
        for (auto& v : g_voices) {
            if (!v.on) { best = &v; break; }
            if (v.env < best->env) best = &v;
        }
        *best = Voice{};
        best->on = best->held = true;
        best->ch = ch;
        best->note = e.a;
        best->vel = e.b / 127.0f;
        best->drum = ch == 9;
        best->p = best->drum ? Patch{1, 0, .001f, e.a < 38 ? .16f : e.a >= 49 ? .5f : .09f, 0, .1f} : kPatches[c.program >> 3 & 15];
    }
}
float midiSample() {
    g_midiTime += 1.0 / kRate;
    while (g_midiAt < g_midi.size() && g_midi[g_midiAt].at <= g_midiTime) midiEvent(g_midi[g_midiAt++]);
    float out = 0;
    bool any = false;
    for (auto& v : g_voices) {
        if (!v.on) continue;
        any = true;
        v.t += 1.0f / kRate;
        if (v.held || v.drum) v.env = envelope(v);
        else {
            v.relT += 1.0f / kRate;
            v.env = v.relFrom * std::max(0.0f, 1 - v.relT / v.p.release);
        }
        if (v.env < .0008f && v.t > .01f) { v.on = false; continue; }
        const auto& c = g_ch[v.ch];
        float s;
        if (v.drum) {
            g_noise = g_noise * 1664525u + 1013904223u;
            const float n = static_cast<int32_t>(g_noise) / 2147483648.0f;
            if (v.note < 37) {   // the bass drums fall in pitch
                v.pc += (45 + 110 * std::exp(-v.t * 40)) / kRate;
                s = std::sin(static_cast<float>(v.pc) * 6.2831853f) * 1.6f + n * .08f;
            } else s = n * .55f;
        } else {
            const double f = 440 * std::pow(2.0, (v.note - 69 + c.bend) / 12.0);
            v.pc += f / kRate;
            v.pm += f * v.p.ratio / kRate;
            v.pc -= std::floor(v.pc);
            v.pm -= std::floor(v.pm);
            const float m = std::sin(static_cast<float>(v.pm) * 6.2831853f) * v.p.index * (.35f + .65f * v.env);
            s = std::sin(static_cast<float>(v.pc) * 6.2831853f + m);
        }
        out += s * v.env * v.vel * c.volume * c.expression;
    }
    if (!any && g_midiAt >= g_midi.size()) g_midiOn = false;
    return out * .16f;
}

void callback(void*, Uint8* stream, int len) {
    auto* out = reinterpret_cast<int16_t*>(stream);
    for (int i = 0; i < len / 2; ++i) {
        float s = 0;
        if (g_wavePos < g_wave.size()) {
            s += g_wave[g_wavePos++] / 32768.0f * .8f;
            if (g_waveLoop && g_wavePos >= g_wave.size()) g_wavePos = 0;
        }
        if (g_toneAt < g_tones.size()) {
            const double hz = g_tones[g_toneAt].hz;
            g_tonePhase += hz / kRate;
            g_tonePhase -= std::floor(g_tonePhase);
            if (hz > 0) s += g_tonePhase < .5 ? .12f : -.12f;
            if (--g_toneLeft <= 0 && ++g_toneAt < g_tones.size()) g_toneLeft = g_tones[g_toneAt].ms * kRate / 1000;
        }
        if (g_midiOn) s += midiSample();
        out[i] = static_cast<int16_t>(std::clamp(s, -1.0f, 1.0f) * 32000);
    }
}

bool open() {
    if (g_dev) return true;
    if (g_tried) return false;
    g_tried = true;
    if (SDL_InitSubSystem(SDL_INIT_AUDIO) != 0) return false;
    SDL_AudioSpec want{}, have{};
    want.freq = kRate;
    want.format = AUDIO_S16SYS;
    want.channels = 1;
    want.samples = 1024;
    want.callback = callback;
    g_dev = SDL_OpenAudioDevice(nullptr, 0, &want, &have, 0);
    if (g_dev) SDL_PauseAudioDevice(g_dev, 0);
    return g_dev != 0;
}
struct Lock {
    Lock() { if (g_dev) SDL_LockAudioDevice(g_dev); }
    ~Lock() { if (g_dev) SDL_UnlockAudioDevice(g_dev); }
};

}  // namespace

int playWave(const std::string& riff, bool loop) {
    SDL_AudioSpec spec{};
    Uint8* buf = nullptr;
    Uint32 len = 0;
    if (!SDL_LoadWAV_RW(SDL_RWFromConstMem(riff.data(), static_cast<int>(riff.size())), 1, &spec, &buf, &len)) return -1;
    SDL_AudioCVT cvt;
    std::vector<int16_t> pcm;
    if (SDL_BuildAudioCVT(&cvt, spec.format, spec.channels, spec.freq, AUDIO_S16SYS, 1, kRate) >= 0) {
        std::vector<Uint8> tmp(static_cast<size_t>(len) * std::max(cvt.len_mult, 1));
        std::copy(buf, buf + len, tmp.begin());
        cvt.buf = tmp.data();
        cvt.len = static_cast<int>(len);
        cvt.len_cvt = static_cast<int>(len);
        if (cvt.needed) SDL_ConvertAudio(&cvt);
        const auto* p = reinterpret_cast<const int16_t*>(tmp.data());
        pcm.assign(p, p + cvt.len_cvt / 2);
    }
    SDL_FreeWAV(buf);
    if (pcm.empty()) return -1;
    const int ms = static_cast<int>(pcm.size() * 1000 / kRate);
    if (open()) {
        Lock l;
        g_wave = std::move(pcm);
        g_wavePos = 0;
        g_waveLoop = loop;
    }
    return ms;
}
void stopWave() { Lock l; g_wave.clear(); g_wavePos = 0; }

void playTones(std::vector<Tone> tones) {
    if (!tones.empty() && !open()) return;
    Lock l;
    g_tones = std::move(tones);
    g_toneAt = 0;
    g_toneLeft = g_tones.empty() ? 0 : g_tones[0].ms * kRate / 1000;
}

bool parseMidi(const std::string& s, std::vector<MidiEvent>& out) {
    auto u8 = [&](size_t i) -> uint32_t { return i < s.size() ? static_cast<uint8_t>(s[i]) : 0; };
    auto be = [&](size_t i, int n) { uint32_t v = 0; while (n--) v = v << 8 | u8(i++); return v; };
    if (s.compare(0, 4, "MThd") != 0) return false;
    const uint32_t div = be(12, 2);
    if (!div || div & 0x8000) return false;
    struct Raw { uint32_t tick; int order; uint8_t st, a, b; uint32_t tempo; };
    std::vector<Raw> raw;
    size_t p = 8 + be(4, 4);
    int order = 0;
    while (p + 8 <= s.size()) {
        const bool track = s.compare(p, 4, "MTrk") == 0;
        const size_t end = std::min(p + 8 + be(p + 4, 4), s.size());
        size_t q = p + 8;
        p = end;
        if (!track) continue;
        uint32_t tick = 0;
        uint8_t st = 0;
        auto var = [&] { uint32_t v = 0; for (int i = 0; i < 4; ++i) { const uint32_t b = u8(q++); v = v << 7 | (b & 127); if (!(b & 128)) break; } return v; };
        while (q < end) {
            tick += var();
            if (u8(q) & 0x80) st = static_cast<uint8_t>(u8(q++));
            if (st == 0xFF) {
                const uint32_t type = u8(q++), n = var();
                if (type == 0x51 && n == 3) raw.push_back({tick, order++, 0xFF, 0, 0, be(q, 3)});
                q += n;
                st = 0;
                if (type == 0x2F) break;
            } else if (st == 0xF0 || st == 0xF7) { const uint32_t n = var(); q += n; st = 0; }
            else if (st >= 0x80) {
                const uint8_t a = static_cast<uint8_t>(u8(q++));
                const uint8_t b = (st >> 4) == 12 || (st >> 4) == 13 ? 0 : static_cast<uint8_t>(u8(q++));
                raw.push_back({tick, order++, st, a, b, 0});
            } else ++q;
        }
    }
    std::sort(raw.begin(), raw.end(), [](const Raw& x, const Raw& y) { return x.tick != y.tick ? x.tick < y.tick : x.order < y.order; });
    double t = 0, spt = 0.5 / div;
    uint32_t last = 0;
    out.clear();
    for (const auto& r : raw) {
        t += (r.tick - last) * spt;
        last = r.tick;
        if (r.st == 0xFF) spt = r.tempo / 1e6 / div;
        else out.push_back({t, r.st, r.a, r.b});
    }
    return true;
}
int playMidi(const std::string& smf) {
    std::vector<MidiEvent> ev;
    if (!parseMidi(smf, ev) || ev.empty()) return -1;
    const int ms = static_cast<int>(ev.back().at * 1000) + 500;
    if (open()) {
        Lock l;
        g_midi = std::move(ev);
        g_midiAt = 0;
        g_midiTime = 0;
        for (auto& v : g_voices) v = Voice{};
        for (auto& c : g_ch) c = Channel{};
        g_midiOn = true;
    }
    return ms;
}
void stopMidi() { Lock l; g_midiOn = false; }

void close() {
    if (g_dev) SDL_CloseAudioDevice(g_dev);
    g_dev = 0;
}

}  // namespace audio
