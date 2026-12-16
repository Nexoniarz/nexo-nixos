// Firefox autoconfig. pref() reapplies values at startup without locking them.
// GPU and font settings are in default.nix.

/*** PRIVACY: tracking & fingerprinting ***/

pref("browser.contentblocking.category", "strict");

pref("privacy.resistFingerprinting", false);
pref("privacy.fingerprintingProtection", true);
pref("privacy.fingerprintingProtection.pbmode", true);
// Every protection except the ones that make sites janky or wrong:
//  ReduceTimerPrecision coarsens JS timers to ~16 ms, so heavy apps stutter
//    (timers still stay at Firefox's normal reduced precision);
//  JSDateTimeUTC makes sites show times in UTC;
//  CanvasImageExtractionPrompt blanks or prompts on canvas reads.
pref("privacy.fingerprintingProtection.overrides", "+AllTargets,-CSSPrefersColorScheme,-ReduceTimerPrecision,-JSDateTimeUTC,-CanvasImageExtractionPrompt");

pref("intl.accept_languages", "en-US, en");
pref("privacy.spoof_english", 2);

pref("layout.css.font-visibility.standard", 1);
pref("layout.css.font-visibility.trackingprotection", 1);
pref("layout.css.font-visibility.private", 1);
pref("layout.css.font-visibility.resistFingerprinting", 1);

// pref("dom.webgpu.enabled", false);

// Changing first-party isolation can invalidate existing session cookies.
pref("privacy.firstparty.isolate", true);

pref("network.http.referer.XOriginTrimmingPolicy", 2);

pref("privacy.globalprivacycontrol.enabled", true);

// WebRTC is disabled; browser-based calls may need it enabled.
pref("media.peerconnection.enabled", false);

/*** PRIVACY: Mozilla data collection ***/

pref("datareporting.healthreport.uploadEnabled", false);
pref("datareporting.policy.dataSubmissionEnabled", false);
pref("datareporting.usage.uploadEnabled", false);
pref("toolkit.telemetry.enabled", false);
pref("toolkit.telemetry.unified", false);
pref("app.shield.optoutstudies.enabled", false);
pref("app.normandy.enabled", false);
pref("nimbus.rollouts.enabled", false);
pref("browser.discovery.enabled", false);

pref("browser.urlbar.quicksuggest.enabled", false);
pref("browser.urlbar.suggest.quicksuggest.sponsored", false);
pref("browser.urlbar.suggest.quicksuggest.nonsponsored", false);
pref("browser.newtabpage.activity-stream.showSponsored", false);
pref("browser.newtabpage.activity-stream.showSponsoredTopSites", false);
pref("browser.newtabpage.activity-stream.feeds.section.topstories", false);
pref("browser.newtabpage.activity-stream.feeds.telemetry", false);
pref("browser.newtabpage.activity-stream.telemetry", false);

pref("toolkit.telemetry.archive.enabled", false);
pref("toolkit.telemetry.updatePing.enabled", false);
pref("toolkit.telemetry.bhrPing.enabled", false);
pref("toolkit.telemetry.firstShutdownPing.enabled", false);
pref("toolkit.telemetry.newProfilePing.enabled", false);
pref("toolkit.telemetry.shutdownPingSender.enabled", false);
pref("toolkit.coverage.opt-out", true);
pref("app.normandy.api_url", "");

// Crash reports stay on disk; nothing is sent automatically.
pref("browser.crashReports.unsubmittedCheck.autoSubmit2", false);
pref("browser.tabs.crashReporting.sendReport", false);

// Add-on recommendations (the about:addons pane talks to third-party analytics).
pref("extensions.getAddons.showPane", false);
pref("extensions.htmlaboutaddons.recommendations.enabled", false);

// The AI chatbot sidebar.
pref("browser.ml.chat.enabled", false);

// Search suggestions send every keystroke typed in the address bar to the search engine.
pref("browser.search.suggest.enabled", false);
pref("browser.urlbar.suggest.searches", false);

/*** SECURITY ***/

pref("dom.security.https_only_mode", true);
// Don't fire a background plain-HTTP request to check sites that are slow over HTTPS.
pref("dom.security.https_only_mode_send_http_background_request", false);

// Show look-alike domains (e.g. Cyrillic letters) as punycode: xn--...
pref("network.IDN_show_punycode", true);

pref("browser.safebrowsing.malware.enabled", true);
pref("browser.safebrowsing.phishing.enabled", true);
pref("browser.safebrowsing.downloads.enabled", true);
pref("browser.safebrowsing.downloads.remote.enabled", false);

/*** NETWORK ***/

pref("network.trr.mode", 5);

pref("network.dns.disablePrefetch", true);
pref("network.prefetch-next", false);
pref("network.http.speculative-parallel-limit", 0);
pref("browser.urlbar.speculativeConnect.enabled", false);
pref("network.captive-portal-service.enabled", false);
pref("network.connectivity-service.enabled", false);

/*** GPU VIDEO DECODING (AMD iGPU, radeonsi VA-API) ***/

pref("media.rdd-ffmpeg.enabled", true);
pref("gfx.webrender.all", true);

/*** SMOOTHNESS (240 Hz display) ***/

// On X11 with EGL, Firefox's frame timer stays at 60 fps; match the monitor.
pref("layout.frame_rate", 240);

// Keep compiled WebRender shaders on disk: no hitches when a page needs a new one.
pref("gfx.webrender.program-binary-disk", true);

/*** LOOK & FEEL ***/

pref("browser.compactmode.show", true);
pref("browser.uidensity", 1);

pref("general.smoothScroll.msdPhysics.enabled", true);

pref("general.autoScroll", true);

pref("browser.tabs.closeWindowWithLastTab", false);

pref("browser.urlbar.trimHttps", false);
pref("browser.urlbar.trimURLs", false);

pref("browser.aboutConfig.showWarning", true);
