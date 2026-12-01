// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Yudharn
// HyperCool WebUI: default values shared by the feature list and the app
var HC = window.HC || (window.HC = {});
(function () {
  'use strict';
  HC.DOZE_AGGRESSIVE = 'light_after_inactive_to=15000,light_pre_idle_to=30000,light_idle_to=900000,light_max_idle_to=1800000,inactive_to=60000,sensing_to=0,locating_to=0,motion_inactive_to=0,idle_after_inactive_to=0,idle_pending_to=60000,quick_doze_delay_to=15000,idle_to=3600000,max_idle_to=21600000';

  HC.SAVER_DEFAULT = 'advertise_is_enabled=true,enable_datasaver=false,disable_launch_boost=true,disable_vibration=false,disable_animation=false,soundtrigger_mode=1,defer_full_backup=true,defer_keyvalue_backup=true,enable_firewall=true,location_mode=3,enable_brightness_adjustment=false,force_all_apps_standby=true,force_background_check=true,disable_optional_sensors=true,disable_aod=true,enable_quick_doze=true,enable_night_mode=true';
})();
