#ifndef YOUTUBE_PLAYER_H
#define YOUTUBE_PLAYER_H

#include "core/error/error_list.h"
#include "core/object/class_db.h"
#include "core/object/object.h"
#include "core/string/ustring.h"

class YouTubePlayer : public Object {
	GDCLASS(YouTubePlayer, Object);

protected:
	static void _bind_methods();

public:
	// Opens the official YouTube embedded player inside the app (WKWebView, no browser).
	Error open_video(const String &p_video_id);
	// Same, with a title shown in the player's top bar.
	Error open_video_titled(const String &p_video_id, const String &p_title);
	Error close_player();
	bool is_available() const;
};

#endif // YOUTUBE_PLAYER_H
