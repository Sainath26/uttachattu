import shared from './words.json';

export const languages: Record<string, string> = {
  'en-IN': 'English',
  'ta-IN': 'தமிழ்',
  'te-IN': 'తెలుగు',
  'hi-IN': 'हिन्दी',
  'kn-IN': 'ಕನ್ನಡ',
};

/** The first letter people learn to read in each language. */
export const letters: Record<string, string> = {
  'en-IN': 'A',
  'ta-IN': 'அ',
  'te-IN': 'అ',
  'hi-IN': 'अ',
  'kn-IN': 'ಅ',
};

/**
 * Wording that differs from the Android app. The Tamil, Telugu, Hindi and
 * Kannada are drafts until a fluent speaker checks them.
 */
export const webWords: Record<string, Record<string, string>> = {
  'en-IN': {
    hostNotice: 'This website is hosted by Vercel. What you send passes through it on the way to our server.',
    voiceWhy: 'The microphone records only while you hold the button. The recording is not saved on this device.',
    localOnly: 'Saved in this browser only. The name is never sent. With a question, only the ticked conditions and allergies are sent.',
    tourYoursText: 'This is optional, and you can do it later from “How it works”.',
    remindSave: 'Add to my calendar',
    remindLocal: 'This makes a calendar file. Open it to save the reminder in your calendar.',
    dropHere: 'Drop the photo here',
    micBlocked: 'The microphone is off for this website. Allow it in the browser, or type instead.',
    cameraError: 'The camera is not available. Allow it for this website in the browser, or choose a photo.',
    dayName: 'Best before date',
    getApp: 'Download the Android app',
  },
  'ta-IN': {
    hostNotice: 'இந்த இணையதளம் Vercel-இல் இயங்குகிறது. நீங்கள் அனுப்புவது அதன் வழியாக எங்கள் சேவையகத்துக்குச் செல்லும்.',
    voiceWhy: 'பொத்தானை அழுத்தும்போது மட்டுமே மைக் பதிவு செய்யும். பதிவு இந்தச் சாதனத்தில் சேமிக்கப்படாது.',
    localOnly: 'இந்த உலாவியில் மட்டுமே சேமிக்கப்படும். பெயர் அனுப்பப்படாது. கேள்வியுடன் தேர்ந்தெடுத்த உடல்நிலையும் ஒவ்வாமையும் மட்டுமே அனுப்பப்படும்.',
    tourYoursText: 'இது விருப்பத்தேர்வு. “இது எப்படி வேலை செய்கிறது” பகுதியில் பிறகும் செய்யலாம்.',
    remindSave: 'என் காலெண்டரில் சேர்',
    remindLocal: 'இது ஒரு காலெண்டர் கோப்பை உருவாக்கும். நினைவூட்டலைச் சேமிக்க அதைத் திறக்கவும்.',
    dropHere: 'படத்தை இங்கே விடவும்',
    micBlocked: 'இந்த இணையதளத்துக்கு மைக் அனுமதி இல்லை. உலாவியில் அனுமதிக்கவும், அல்லது தட்டச்சு செய்யவும்.',
    cameraError: 'கேமரா கிடைக்கவில்லை. உலாவியில் இந்த இணையதளத்துக்கு அனுமதிக்கவும், அல்லது படத்தைத் தேர்ந்தெடுக்கவும்.',
    dayName: 'பயன்படுத்த உகந்த கடைசி தேதி',
    getApp: 'Android செயலியைப் பதிவிறக்கு',
  },
  'te-IN': {
    hostNotice: 'ఈ వెబ్‌సైట్ Vercel లో నడుస్తుంది. మీరు పంపేది దాని ద్వారా మా సర్వర్‌కు వెళ్తుంది.',
    voiceWhy: 'బటన్ నొక్కి ఉంచినప్పుడే మైక్ రికార్డ్ చేస్తుంది. రికార్డింగ్ ఈ పరికరంలో సేవ్ కాదు.',
    localOnly: 'ఈ బ్రౌజర్‌లోనే సేవ్ అవుతుంది. పేరు ఎప్పుడూ పంపబడదు. ప్రశ్నతో పాటు ఎంచుకున్న సమస్యలు, అలెర్జీలు మాత్రమే పంపబడతాయి.',
    tourYoursText: 'ఇది ఐచ్ఛికం. “ఇది ఎలా పనిచేస్తుంది” నుంచి తర్వాత కూడా చేయవచ్చు.',
    remindSave: 'నా క్యాలెండర్‌కు చేర్చండి',
    remindLocal: 'ఇది ఒక క్యాలెండర్ ఫైల్ తయారు చేస్తుంది. రిమైండర్ సేవ్ చేయడానికి దాన్ని తెరవండి.',
    dropHere: 'ఫోటోను ఇక్కడ వదలండి',
    micBlocked: 'ఈ వెబ్‌సైట్‌కు మైక్ అనుమతి లేదు. బ్రౌజర్‌లో అనుమతించండి, లేదా టైప్ చేయండి.',
    cameraError: 'కెమెరా అందుబాటులో లేదు. బ్రౌజర్‌లో ఈ వెబ్‌సైట్‌కు అనుమతించండి, లేదా ఫోటో ఎంచుకోండి.',
    dayName: 'వాడటానికి చివరి తేదీ',
    getApp: 'Android యాప్‌ను డౌన్‌లోడ్ చేయండి',
  },
  'hi-IN': {
    hostNotice: 'यह वेबसाइट Vercel पर चलती है। आप जो भेजते हैं, वह इससे होकर हमारे सर्वर तक जाता है।',
    voiceWhy: 'बटन दबाए रखने पर ही माइक रिकॉर्ड करता है। रिकॉर्डिंग इस डिवाइस में सेव नहीं होती।',
    localOnly: 'यह सिर्फ़ इस ब्राउज़र में सेव होता है। नाम कभी नहीं भेजा जाता। सवाल के साथ सिर्फ़ चुनी हुई बीमारियाँ और एलर्जी भेजी जाती हैं।',
    tourYoursText: 'यह वैकल्पिक है। “यह कैसे काम करता है” से बाद में भी कर सकते हैं।',
    remindSave: 'मेरे कैलेंडर में जोड़ें',
    remindLocal: 'इससे एक कैलेंडर फ़ाइल बनती है। रिमाइंडर सेव करने के लिए उसे खोलें।',
    dropHere: 'फ़ोटो यहाँ छोड़ें',
    micBlocked: 'इस वेबसाइट के लिए माइक बंद है। ब्राउज़र में अनुमति दें, या टाइप करें।',
    cameraError: 'कैमरा उपलब्ध नहीं है। ब्राउज़र में इस वेबसाइट को अनुमति दें, या फ़ोटो चुनें।',
    dayName: 'इस्तेमाल की आख़िरी तारीख',
    getApp: 'Android ऐप डाउनलोड करें',
  },
  'kn-IN': {
    hostNotice: 'ಈ ವೆಬ್‌ಸೈಟ್ Vercel ನಲ್ಲಿ ನಡೆಯುತ್ತದೆ. ನೀವು ಕಳುಹಿಸುವುದು ಅದರ ಮೂಲಕ ನಮ್ಮ ಸರ್ವರ್‌ಗೆ ಹೋಗುತ್ತದೆ.',
    voiceWhy: 'ಬಟನ್ ಒತ್ತಿ ಹಿಡಿದಾಗ ಮಾತ್ರ ಮೈಕ್ರೊಫೋನ್ ರೆಕಾರ್ಡ್ ಮಾಡುತ್ತದೆ. ರೆಕಾರ್ಡಿಂಗ್ ಈ ಸಾಧನದಲ್ಲಿ ಉಳಿಯುವುದಿಲ್ಲ.',
    localOnly: 'ಈ ಬ್ರೌಸರ್‌ನಲ್ಲಿ ಮಾತ್ರ ಉಳಿಸಲಾಗುತ್ತದೆ. ಹೆಸರನ್ನು ಎಂದಿಗೂ ಕಳುಹಿಸುವುದಿಲ್ಲ. ಪ್ರಶ್ನೆಯ ಜೊತೆ ಆಯ್ಕೆ ಮಾಡಿದ ಆರೋಗ್ಯ ಸಮಸ್ಯೆಗಳು ಮತ್ತು ಅಲರ್ಜಿಗಳನ್ನು ಮಾತ್ರ ಕಳುಹಿಸಲಾಗುತ್ತದೆ.',
    tourYoursText: 'ಇದು ಐಚ್ಛಿಕ. “ಇದು ಹೇಗೆ ಕೆಲಸ ಮಾಡುತ್ತದೆ” ಇಂದ ನಂತರವೂ ಮಾಡಬಹುದು.',
    remindSave: 'ನನ್ನ ಕ್ಯಾಲೆಂಡರ್‌ಗೆ ಸೇರಿಸಿ',
    remindLocal: 'ಇದು ಕ್ಯಾಲೆಂಡರ್ ಫೈಲ್ ಮಾಡುತ್ತದೆ. ಜ್ಞಾಪನೆಯನ್ನು ಉಳಿಸಲು ಅದನ್ನು ತೆರೆಯಿರಿ.',
    dropHere: 'ಫೋಟೋವನ್ನು ಇಲ್ಲಿ ಬಿಡಿ',
    micBlocked: 'ಈ ವೆಬ್‌ಸೈಟ್‌ಗೆ ಮೈಕ್ ಅನುಮತಿ ಇಲ್ಲ. ಬ್ರೌಸರ್‌ನಲ್ಲಿ ಅನುಮತಿಸಿ, ಅಥವಾ ಟೈಪ್ ಮಾಡಿ.',
    cameraError: 'ಕ್ಯಾಮೆರಾ ಲಭ್ಯವಿಲ್ಲ. ಬ್ರೌಸರ್‌ನಲ್ಲಿ ಈ ವೆಬ್‌ಸೈಟ್‌ಗೆ ಅನುಮತಿಸಿ, ಅಥವಾ ಫೋಟೋ ಆಯ್ಕೆಮಾಡಿ.',
    dayName: 'ಬಳಸಬಹುದಾದ ಕೊನೆಯ ದಿನ',
    getApp: 'Android ಆ್ಯಪ್ ಡೌನ್‌ಲೋಡ್ ಮಾಡಿ',
  },
};

const words = shared as Record<string, Record<string, string>>;

export const wording = (locale: string, key: string): string =>
  webWords[locale]?.[key] ?? words[locale]?.[key] ?? words['en-IN'][key] ?? key;
