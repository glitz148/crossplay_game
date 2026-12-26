extends RefCounted

const DEFAULT_RELAY_URL := "ws://127.0.0.1:9080"


static func relay_url() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--relay="):
			return arg.trim_prefix("--relay=")
	return DEFAULT_RELAY_URL
