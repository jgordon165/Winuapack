// Sound for the Win16 layer: one wave at a time (sndPlaySound), the PC
// speaker's notes (SOUND.DRV) and MIDI files (MCI's sequencer), mixed.
#pragma once

#include <cstdint>
#include <string>
#include <vector>

namespace audio {

// Each returns how long it plays, in milliseconds, or -1 when it can't.
int playWave(const std::string& riff, bool loop);
void stopWave();
int playMidi(const std::string& smf);
void stopMidi();
struct Tone { double hz; double ms; };
void playTones(std::vector<Tone> tones);
void close();

// A Standard MIDI File as timed channel messages (used by the tests too).
struct MidiEvent { double at; uint8_t status, a, b; };   // seconds
bool parseMidi(const std::string& smf, std::vector<MidiEvent>& out);

}  // namespace audio
