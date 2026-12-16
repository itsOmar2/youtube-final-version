#ifndef YOUTUBE_PLAYER_IOS_H
#define YOUTUBE_PLAYER_IOS_H

// Plain C interface between the Godot-facing C++ class and the UIKit code.
// This header must NOT include any Godot headers.
#ifdef __cplusplus
extern "C" {
#endif

// Returns true if the request was accepted (player will be presented on the main thread).
bool yt_present_player(const char *video_id, const char *title);
void yt_close_player(void);

#ifdef __cplusplus
}
#endif

#endif
