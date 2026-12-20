-- Credentials are injected in memory by StoreSwitch. Never log these variables.
property targetEmail : "__STORE_SWITCH_APPLE_ID__"
property targetPassword : "__STORE_SWITCH_PASSWORD__"

-- macOS 27 / App Store 3.0 support (0.3.0):
--  * the sign-in fields are nested (sheet > sheet > scroll area > text field), so search the sheet recursively
--  * menu titles are matched against English, Chinese and Japanese names
--  * the Apple ID is written through accessibility instead of keystrokes, so an active IME (pinyin etc.) cannot garble it
--  * wait for "Sign In" to appear after signing out instead of a single attempt
--  * when Apple offers the two-factor upgrade, choose Other Options > Don't Upgrade (verification codes are left to the user)

on localeIsChinese()
	set lang to ""
	try
		set lang to do shell script "defaults read -g AppleLanguages 2>/dev/null | sed -n '2{s/[\" ,]//g;p;}'"
	end try
	if lang is "" then
		try
			set lang to do shell script "defaults read -g AppleLocale 2>/dev/null"
		end try
	end if
	if lang is "" then
		try
			set lang to user locale of (system info)
		end try
	end if
	return lang starts with "zh"
end localeIsChinese

on localizedText(chineseText, englishText)
	if my localeIsChinese() then return chineseText
	return englishText
end localizedText

on withEllipsis(nameList)
	set out to {}
	repeat with n in nameList
		set n to contents of n
		set end of out to n
		set end of out to n & "…"
		set end of out to n & "..."
	end repeat
	return out
end withEllipsis

on ensureFront()
	tell application "App Store" to activate
	tell application "System Events" to tell process "App Store"
		try
			set frontmost to true
		end try
	end tell
end ensureFront

-- Collect every text field under el (depth-limited), in document order.
on collectFields(el, depth, acc)
	tell application "System Events"
		set kids to {}
		try
			set kids to UI elements of el
		end try
		repeat with k in kids
			set kRef to contents of k
			set r to ""
			try
				set r to role of kRef
			end try
			set sr to ""
			if r is "AXStaticText" then
				try
					set sr to subrole of kRef
				end try
			end if
			if r is "AXTextField" or r is "AXSecureTextField" or sr is "AXSecureTextField" then
				set end of acc to kRef
			else if depth > 0 then
				my collectFields(kRef, depth - 1, acc)
			end if
		end repeat
	end tell
end collectFields

-- Apple's "upgrade to two-factor authentication" prompt: Other Options > Don't Upgrade.
-- System Events cannot read SwiftUI button labels, so a small JavaScript (JXA) helper talks to the
-- accessibility API directly. It runs as a child of StoreSwitch and uses its Accessibility permission.
-- It receives no credentials. Returns "pressed <what>", "none" or "error".
on axHelper(mode)
	set js to "// Embedded in the AppleScript as a string: use single quotes only, no double quotes, no backslashes.
// argv: mode [bundleId] [extra names...]
//   mode: step (Don't Upgrade, else Other Options) | dont (Don't Upgrade only) | fallback (Don't Upgrade, else 2nd button of the innermost sheet)
//         a 'dry' prefix (drystep, dryfallback...) reports without pressing; names lists the Other Options translations
ObjC.import('AppKit');
ObjC.bindFunction('AXUIElementCreateApplication', ['id', ['int']]);
ObjC.bindFunction('AXUIElementCopyAttributeValue', ['int', ['id', 'id', 'id*']]);
ObjC.bindFunction('AXUIElementPerformAction', ['int', ['id', 'id']]);
function run(argv) {
  var mode = argv.length > 0 ? argv[0] : 'step';
  var bid = argv.length > 1 ? argv[1] : 'com.apple.AppStore';
  var extra = argv.slice(2);
  var dry = mode.indexOf('dry') == 0;
  if (dry) mode = mode.substring(3);
  var apos = String.fromCharCode(39);
  var dont = ['アップグレードしない', 'Don' + apos + 't Upgrade', 'Don’t Upgrade', '不升级', '不升級', '不要升级', '不要升級'].concat(extra);
  var other = ['その他のオプション', 'Other Options', '其他选项', '其他選項'];
  // The Other Options label ships with macOS (AuthKitUI, key OTHER_OPTIONS): read every language from it.
  var tables = ['/System/Library/PrivateFrameworks/AuthKitUI.framework/Versions/A/Resources/Localizable.loctable',
                '/System/Library/PrivateFrameworks/AuthKitUI.framework/Resources/Localizable.loctable'];
  for (var p = 0; p < tables.length; p++) {
    try {
      var d = $.NSDictionary.dictionaryWithContentsOfFile(tables[p]);
      if (d.isNil()) continue;
      var langs = d.allKeys;
      for (var i = 0; i < langs.count; i++) {
        try {
          var v = ObjC.unwrap(d.objectForKey(langs.objectAtIndex(i)).objectForKey('OTHER_OPTIONS'));
          if (typeof v == 'string' && v.length > 0 && other.indexOf(v) < 0) other.push(v);
        } catch (e1) {}
      }
      break;
    } catch (e2) {}
  }
  if (mode == 'names') return other.length + ' ' + other.join('|');

  var apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier(bid);
  if (apps.count == 0) return 'none';
  var root = $.AXUIElementCreateApplication(apps.objectAtIndex(0).processIdentifier);
  function get(e, a) { var r = Ref(); return $.AXUIElementCopyAttributeValue(e, $(a), r) == 0 ? r[0] : null; }
  function str(e, a) { var v = get(e, a); if (v == null) return ''; try { v = ObjC.unwrap(v); } catch (x) { return ''; } return (typeof v == 'string') ? v : ''; }
  function kids(e) { var k = get(e, 'AXChildren'); var out = []; if (k) { for (var i = 0; i < k.count; i++) out.push(k.objectAtIndex(i)); } return out; }

  // Only look inside sheets, never in the App Store window itself.
  var sheets = [];
  var wins = get(root, 'AXWindows');
  if (wins) { for (var w = 0; w < wins.count; w++) { var wk = kids(wins.objectAtIndex(w)); for (var j = 0; j < wk.length; j++) { if (str(wk[j], 'AXRole') == 'AXSheet') sheets.push(wk[j]); } } }
  if (sheets.length == 0) return 'none';

  function findBtn(e, names, depth) {
    if (str(e, 'AXRole') == 'AXButton') {
      if (names.indexOf(str(e, 'AXTitle')) >= 0 || names.indexOf(str(e, 'AXDescription')) >= 0) return e;
    }
    if (depth > 12) return null;
    var ks = kids(e);
    for (var i = 0; i < ks.length; i++) { var r = findBtn(ks[i], names, depth + 1); if (r) return r; }
    return null;
  }
  function innermostSheet(e, depth, best) {
    var ks = kids(e);
    for (var i = 0; i < ks.length; i++) {
      if (str(ks[i], 'AXRole') == 'AXSheet') {
        if (depth + 1 > best.depth) { best.depth = depth + 1; best.el = ks[i]; }
        innermostSheet(ks[i], depth + 1, best);
      } else if (depth < 10) {
        innermostSheet(ks[i], depth, best);
      }
    }
    return best;
  }

  var target = null, label = '';
  for (var s = 0; s < sheets.length && !target; s++) {
    target = findBtn(sheets[s], dont, 0);
    if (target) { label = 'dont-upgrade'; break; }
    if (mode == 'step') { target = findBtn(sheets[s], other, 0); if (target) { label = 'other-options'; break; } }
  }
  if (!target && mode == 'fallback') {
    var best = innermostSheet(sheets[0], 0, { depth: 0, el: sheets[0] });
    var btns = kids(best.el).filter(function (k) { return str(k, 'AXRole') == 'AXButton' && str(k, 'AXTitle').length > 0; });
    // Only the options sheet stacked on the security prompt (sign-in > security > options) qualifies,
    // so this can never hit Sign In / Cancel of the sign-in sheet itself.
    if (best.depth >= 3 && btns.length == 2) { target = btns[1]; label = 'fallback'; }
  }
  if (!target) return 'none';
  if (dry) return 'would-press ' + label;
  var rc = $.AXUIElementPerformAction(target, $('AXPress'));
  return (rc == 0 ? 'pressed ' : 'press-failed ') + label;
}"
	try
		return do shell script "/usr/bin/osascript -l JavaScript -e " & quoted form of js & " " & quoted form of mode
	on error
		return "error"
	end try
end axHelper

on isSecureField(tf)
	tell application "System Events"
		try
			if (role of tf as text) is "AXSecureTextField" then return true
		end try
		try
			-- AXSubrole is stable across locales; the description is localized.
			if (subrole of tf as text) is "AXSecureTextField" then return true
		end try
		try
			if (description of tf as text) is "secure text field" then return true
		end try
	end tell
	return false
end isSecureField

-- Returns {sheetFound, idField, secureField}; fields are missing value when absent.
on probeSheet()
	tell application "System Events" to tell process "App Store"
		try
			if (count of sheets of window 1) is 0 then return {false, missing value, missing value}
			set acc to {}
			my collectFields(sheet 1 of window 1, 6, acc)
			set idField to missing value
			set secField to missing value
			repeat with tf in acc
				set tfRef to contents of tf
				if my isSecureField(tfRef) then
					if secField is missing value then set secField to tfRef
				else
					if idField is missing value then set idField to tfRef
				end if
			end repeat
			return {true, idField, secField}
		on error
			return {false, missing value, missing value}
		end try
	end tell
end probeSheet

-- Apple ID: write the value through accessibility so an input method cannot intercept it.
on fillIdField(tf, txt, shouldSubmit)
	my ensureFront()
	tell application "System Events" to tell process "App Store"
		try
			set focused of tf to true
		end try
		delay 0.3
		set didSet to false
		try
			set value of tf to txt
			delay 0.3
			if (value of tf as text) is txt then set didSet to true
		end try
		if not didSet then
			keystroke "a" using command down
			delay 0.2
			keystroke txt
			delay 0.3
		end if
		if shouldSubmit then
			key code 36
			delay 0.3
		end if
	end tell
end fillIdField

-- Password: secure fields force a Roman input source, so keystrokes are safe here.
on typeSecret(tf, txt)
	my ensureFront()
	tell application "System Events" to tell process "App Store"
		try
			set focused of tf to true
		end try
		delay 0.3
		keystroke txt
		delay 0.3
		key code 36
		delay 0.3
	end tell
end typeSecret

on findStoreMenu(storeNames)
	tell application "System Events" to tell process "App Store"
		repeat with menuBarItem in menu bar items of menu bar 1
			if storeNames contains (name of menuBarItem) then return contents of menuBarItem
		end repeat
	end tell
	return missing value
end findStoreMenu

-- Opens the menu and clicks the first matching item. Returns true when clicked.
on clickMenuItem(storeMenu, candidates)
	tell application "System Events" to tell process "App Store"
		click storeMenu
		delay 0.5
		repeat with candidate in candidates
			try
				click menu item (contents of candidate) of menu 1 of storeMenu
				return true
			end try
		end repeat
		key code 53
		delay 0.3
	end tell
	return false
end clickMenuItem

on run
	tell application "App Store" to activate
	delay 1.5

	set storeNames to {"Store", "商店", "ストア"}
	set signInCandidates to my withEllipsis({"Sign In", "登录", "サインイン"})
	set signOutCandidates to my withEllipsis({"Sign Out", "退出登录", "サインアウト"})

	my ensureFront()
	delay 1.5
	tell application "System Events" to tell process "App Store"
		repeat 3 times
			if (count of sheets of window 1) is 0 then exit repeat
			key code 53
			delay 0.5
		end repeat
	end tell

	set storeMenu to my findStoreMenu(storeNames)
	if storeMenu is missing value then error (my localizedText("找不到 App Store 的“Store”菜单。", "Could not find the App Store “Store” menu."))

	if my clickMenuItem(storeMenu, signOutCandidates) then delay 2

	set clickedSignIn to false
	repeat 10 times
		set storeMenu to my findStoreMenu(storeNames)
		if storeMenu is not missing value then
			if my clickMenuItem(storeMenu, signInCandidates) then
				set clickedSignIn to true
				exit repeat
			end if
		end if
		delay 1
	end repeat
	if not clickedSignIn then error (my localizedText("找不到 App Store 的登录菜单项。", "Could not find the App Store sign-in menu item."))

	set probe to {false, missing value, missing value}
	repeat 20 times
		delay 0.5
		set probe to my probeSheet()
		if (item 1 of probe) and ((item 2 of probe is not missing value) or (item 3 of probe is not missing value)) then exit repeat
	end repeat
	if not (item 1 of probe) then error (my localizedText("App Store 登录窗口没有出现。", "The App Store sign-in window did not appear."))
	delay 0.8
	set probe to my probeSheet()

	set idField to item 2 of probe
	set secField to item 3 of probe
	if idField is not missing value then
		if secField is missing value then
			my fillIdField(idField, targetEmail, true)
			repeat 20 times
				delay 0.5
				set probe to my probeSheet()
				if (item 1 of probe) and (item 3 of probe is not missing value) then exit repeat
			end repeat
			if not ((item 1 of probe) and (item 3 of probe is not missing value)) then error (my localizedText("提交 Apple ID 后没有识别到密码框。", "The password field was not detected after submitting the Apple ID."))
		else
			my fillIdField(idField, targetEmail, false)
			set probe to my probeSheet()
		end if
	end if

	set secField to item 3 of probe
	if secField is missing value then error (my localizedText("没有识别到 App Store 密码框。", "The App Store password field was not detected."))
	my typeSecret(secField, targetPassword)

	set skipPresses to 0
	set helperCalls to 0
	set afterOther to -1
	repeat 60 times
		delay 0.5
		set probe to my probeSheet()
		if not (item 1 of probe) then return "completed"
		if skipPresses < 3 and helperCalls < 30 then
			set helperCalls to helperCalls + 1
			-- step: Don't Upgrade, else Other Options. After Other Options: wait for Don't Upgrade,
			-- then fall back to the second button of the innermost sheet (the label comes from Apple's server).
			set helperMode to "step"
			if afterOther ≥ 0 then
				if afterOther < 3 then
					set helperMode to "dont"
				else
					set helperMode to "fallback"
				end if
				set afterOther to afterOther + 1
			end if
			set r to my axHelper(helperMode)
			if r starts with "pressed" then
				set skipPresses to skipPresses + 1
				if r ends with "other-options" then
					set afterOther to 0
				else
					set skipPresses to 3
				end if
				delay 1.5
			end if
		end if
	end repeat
	return "needs_attention"
end run
