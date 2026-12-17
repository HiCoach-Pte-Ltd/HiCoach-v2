# Airwallex's card screen (airwallex_payment_flutter) crashes in a shrunk
# release build without these (its guide, "Installation", Android).
-keep class org.xmlpull.v1.XmlPullParser { *; }
-keep interface org.xmlpull.v1.XmlPullParser { *; }
