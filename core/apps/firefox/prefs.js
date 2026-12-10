// Firefox autoconfig. pref() reapplies values at startup without locking them.
// GPU and font settings are in default.nix.

/*** PRIVACY: tracking & fingerprinting ***/

pref("browser.contentblocking.category", "strict");

pref("privacy.resistFingerprinting", false);
pref("privacy.fingerprintingProtection", true);
pref("privacy.fingerprintingProtection.pbmode", true);
pref("privacy.fingerprintingProtection.overrides", "+AllTargets,-CSSPrefersColorScheme");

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

/*** SECURITY ***/

pref("dom.security.https_only_mode", true);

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

/*** LOOK & FEEL ***/

pref("browser.compactmode.show", true);
pref("browser.uidensity", 1);

pref("general.smoothScroll.msdPhysics.enabled", true);

pref("general.autoScroll", true);

pref("browser.tabs.closeWindowWithLastTab", false);

pref("browser.urlbar.trimHttps", false);
pref("browser.urlbar.trimURLs", false);

pref("browser.aboutConfig.showWarning", true);
