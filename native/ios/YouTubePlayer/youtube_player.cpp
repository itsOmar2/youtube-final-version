#include "youtube_player.h"

#include "core/config/engine.h"
#include "youtube_player_ios.h"

static YouTubePlayer *g_youtube_player_singleton = nullptr;

void YouTubePlayer::_bind_methods() {
	ClassDB::bind_method(D_METHOD("open_video", "video_id"), &YouTubePlayer::open_video);
	ClassDB::bind_method(D_METHOD("open_video_titled", "video_id", "title"), &YouTubePlayer::open_video_titled);
	ClassDB::bind_method(D_METHOD("close_player"), &YouTubePlayer::close_player);
	ClassDB::bind_method(D_METHOD("is_available"), &YouTubePlayer::is_available);
}

Error YouTubePlayer::open_video(const String &p_video_id) {
	return open_video_titled(p_video_id, String());
}

Error YouTubePlayer::open_video_titled(const String &p_video_id, const String &p_title) {
	String id = p_video_id.strip_edges();
	if (id.length() != 11) {
		return ERR_INVALID_PARAMETER;
	}
	for (int i = 0; i < id.length(); i++) {
		char32_t c = id[i];
		bool valid = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-';
		if (!valid) {
			return ERR_INVALID_PARAMETER;
		}
	}
	CharString id_utf8 = id.utf8();
	CharString title_utf8 = p_title.utf8();
	return yt_present_player(id_utf8.get_data(), title_utf8.get_data()) ? OK : ERR_UNAVAILABLE;
}

Error YouTubePlayer::close_player() {
	yt_close_player();
	return OK;
}

bool YouTubePlayer::is_available() const {
	return true;
}

extern "C" void register_youtube_player_types() {
	GDREGISTER_CLASS(YouTubePlayer);
	g_youtube_player_singleton = memnew(YouTubePlayer);
	Engine::get_singleton()->add_singleton(Engine::Singleton("YouTubePlayer", g_youtube_player_singleton));
}

extern "C" void unregister_youtube_player_types() {
	if (g_youtube_player_singleton) {
		Engine::get_singleton()->remove_singleton("YouTubePlayer");
		memdelete(g_youtube_player_singleton);
		g_youtube_player_singleton = nullptr;
	}
}
