#!/usr/bin/env bash

get_current_net_ssid() {
	echo "$(nmcli -t -f ACTIVE,SSID dev wifi | grep '^yes' | cut -d: -f2)"
}

get_current_net_signal() {
	echo "$(nmcli -t -f ACTIVE,SIGNAL dev wifi | grep '^yes' | cut -d: -f2)"
}

get_wifi_status() {
	echo "$(nmcli radio wifi)"
}

get_nets() {
	nmcli -t -f BSSID,SSID,SECURITY,SIGNAL dev wifi list \
		| sed 's/\\:/{COLON}/g' \
		| jq -R -s '
			split("\n") |
			map(select(length > 0)) |
			map(
				split(":") |
				{
					bssid:    .[0] | gsub("{COLON}"; ":"),
					ssid:     .[1],
					security: .[2],
					signal:   (.[3] // "0" | tonumber)
				}
			) |
			map(select(.ssid != "" and .ssid != null)) |
			group_by(.ssid) |
			map(max_by(.signal)) |
			sort_by(.signal) | reverse
		' | jq -c '.[]' \
	| while IFS= read -r json; do
		bssid=$(jq -r '.bssid' <<< "$json")
		ssid=$(jq -r '.ssid' <<< "$json")
		security=$(jq -r '.security' <<< "$json")
		signal=$(jq -r '.signal' <<< "$json")

		display_text=$(printf "%-30s %-15s %-10s" "$ssid" "$security" "$signal%")

		echo -en "${bssid} ${ssid// /_}\0display\x1f${display_text}\n"
	done
}

show_menu() {
	echo -e "<b>Refresh</b>"
	local col1=20
	local col2=20
	local col3=15	
	if [[ "$(get_current_net_ssid)" != "" ]]; then 
		echo -e "<b>Disconnect from $(get_current_net_ssid)</b>"
	fi
	if [[ "$(get_wifi_status)" == "enabled" ]]; then
		echo -e "<b>Disable Wi-Fi</b>"
	else
		echo -e "<b>Enable Wi-Fi</b>"
	fi
	get_nets
}

show_net_menu() {
	local bssid=$1
	local ssid=$2
	echo -en "CONNECT|||${bssid}\0display\x1fConnect\n"
	if nmcli con show "$ssid" > /dev/null 2>&1; then
		echo -e "Forget"
	fi
}

show_password_menu() {
	local bssid=$1
	echo -e "\0prompt\x1fPassword:"
}

connect_to_net() {
	local selected_bssid=$1
	local selected_ssid=$2
	choice=$(show_net_menu "$selected_bssid" "$selected_ssid" | rofi -dmenu -i -markup-rows -p "$selected_ssid:")
	if [[ -z "$choice" ]]; then
		exit 0
	fi
			
	case "$choice" in
		"CONNECT|||"*)
			security=$(nmcli -t -f BSSID,SSID,SECURITY,SIGNAL dev wifi list | grep "$selected_ssid" | cut -d: -f3 | head -1)
			
			if nmcli con show "$selected_ssid" > /dev/null 2>&1; then
				output=$(nmcli dev wifi con "$selected_ssid" 2>&1)
				if [[ $? -eq 0 ]]; then
					notify-send "Connected to $selected_ssid"
				else
					notify-send "Connection failed" "$output"
				fi
			elif [[ "$security" == "--" ]] || [[ -z "$security" ]]; then
				output=$(nmcli dev wifi con "$selected_ssid" 2>&1)
				if [[ $? -eq 0 ]]; then
					notify-send "Connected to $selected_ssid"
				else
					notify-send "Connection failed" "$output"
				fi
			else
				password=$(rofi -dmenu -password -p "Password for $selected_ssid: " 2>/dev/null)
				if [[ -n "$password" ]]; then
					output=$(nmcli dev wifi con "$selected_ssid" password "$password" 2>&1)
					if [[ $? -eq 0 ]]; then
						notify-send "Connected to $selected_ssid"
					else
						if echo "$output" | grep -q "Secrets were required"; then
							notify-send "Wrong password" "Failed to connect to $selected_ssid"
							nmcli con delete "$selected_ssid" > /dev/null 2>&1
						else
							notify-send "Connection error" "$output"
						fi
					fi
				else
					notify-send "Connection cancelled"
				fi
			fi
			exit 0
		;;
		"Forget")
			nmcli con delete "$selected_ssid" > /dev/null 2>&1
			notify-send "Connection deleted"
			exit 0
	esac					
}

while true; do
	choice=$(show_menu | uniq -u | rofi -dmenu -i -markup-rows -p "Network:")

	if [[ -z "$choice" ]]; then
		exit 0
	fi
	case "$choice" in
		*"Disconnect from"*)
			nmcli con down "$(get_current_net_ssid)" > /dev/null 2>&1
			;;
		*"Disable Wi-Fi"*)
			nmcli radio wifi off > /dev/null 2>&1
			;;
		*"Enable Wi-Fi"*)
			nmcli radio wifi on > /dev/null 2>&1
			;;
		*"Refresh"*)
			nmcli dev wifi list --rescan yes > /dev/null 2>&1
			notify-send "Refreshing..."
			continue
			;;
		*)
			IFS=' ' read -r selected_bssid selected_ssid_escaped <<< "$choice"
			selected_ssid="${selected_ssid_escaped//_/ }"  

			connect_to_net "$selected_bssid" "$selected_ssid"
		;;
		esac
done

