const languages = {'en-IN': 'English', 'ta-IN': 'தமிழ்', 'te-IN': 'తెలుగు'};

const localized = {
  'capture': [
    'Scan the food label',
    'உணவுப் பொட்டலத்தை ஸ்கேன் செய்யவும்',
    'ఆహార లేబుల్‌ను స్కాన్ చేయండి',
  ],
  'guide': [
    'Include the ingredients and nutrition table headings.',
    'உட்பொருட்களும் ஊட்டச்சத்து அட்டவணைத் தலைப்புகளும் தெரிய வேண்டும்.',
    'పదార్థాలు, పోషక పట్టిక శీర్షికలు కనిపించేలా తీయండి.',
  ],
  'captureAction': ['Take photo', 'படம் எடு', 'ఫోటో తీయండి'],
  'fixture': [
    'Open synthetic example',
    'மாதிரி லேபிளைத் திறக்கவும்',
    'నమూనా లేబుల్ తెరవండి',
  ],
  'fixtureBadge': ['Synthetic example', 'மாதிரி லேபிள்', 'నమూనా లేబుల్'],
  'connect': ['Connect', 'இணை', 'కనెక్ట్ చేయండి'],
  'access': [
    'Private demo access code',
    'சோதனை அணுகல் குறியீடு',
    'డెమో యాక్సెస్ కోడ్',
  ],
  'send': ['Send crop', 'பகுதியை அனுப்பு', 'ఎంచుకున్న భాగాన్ని పంపండి'],
  'retake': ['Retake', 'மீண்டும் படம் எடு', 'మళ్లీ ఫోటో తీయండి'],
  'close': ['Close', 'மூடு', 'మూసివేయండి'],
  'reading': [
    'Reading the label…',
    'லேபிளைப் படிக்கிறோம்…',
    'లేబుల్ చదువుతున్నాం…',
  ],
  'waiting': [
    'Still reading. This may take a moment.',
    'இன்னும் படிக்கிறோம். சிறிது நேரம் ஆகலாம்.',
    'ఇంకా చదువుతున్నాం. కొంచెం సమయం పట్టవచ్చు.',
  ],
  'translating': ['Translating…', 'மொழிபெயர்க்கிறோம்…', 'అనువదిస్తున్నాం…'],
  'ingredients': ['Ingredients', 'உட்பொருட்கள்', 'పదార్థాలు'],
  'declaration': ['Allergen statement', 'ஒவ்வாமைத் தகவல்', 'అలెర్జీ సమాచారం'],
  'unknown': [
    'Allergen information unclear. Check the pack.',
    'ஒவ்வாமைத் தகவல் தெளிவில்லை. பொட்டலத்தைப் பார்க்கவும்.',
    'అలెర్జీ సమాచారం స్పష్టంగా లేదు. ప్యాక్ చూడండి.',
  ],
  'nutrition': ['Nutrition', 'ஊட்டச்சத்து', 'పోషక విలువలు'],
  'portion': ['Portion', 'அளவு', 'పరిమాణం'],
  'printed': ['As printed', 'லேபிளில் உள்ளபடி', 'లేబుల్ ప్రకారం'],
  'calculated': ['Calculated', 'கணக்கிட்டது', 'లెక్కించినది'],
  'whole': ['Whole pack', 'முழுப் பொட்டலம்', 'మొత్తం ప్యాక్'],
  'original': ['Original label', 'அசல் லேபிள்', 'అసలు లేబుల్'],
  'add': [
    'Add another panel',
    'மற்றொரு பகுதியைச் சேர்',
    'మరొక భాగాన్ని జోడించండి',
  ],
  'new': [
    'Scan another pack',
    'வேறொரு பொட்டலத்தை ஸ்கேன் செய்',
    'మరొక ప్యాక్ స్కాన్ చేయండి',
  ],
  'listen': ['Listen', 'கேட்க', 'వినండి'],
  'stop': ['Stop', 'நிறுத்து', 'ఆపండి'],
  'partial': [
    'Some details are unclear. Include the heading and retake.',
    'சில விவரங்கள் தெளிவில்லை. தலைப்பையும் சேர்த்துப் படம் எடுக்கவும்.',
    'కొన్ని వివరాలు స్పష్టంగా లేవు. శీర్షికతో మళ్లీ ఫోటో తీయండి.',
  ],
  'conflict': [
    'The readings differ. Compare with your package.',
    'அளவுகள் வேறுபடுகின்றன. பொட்டலத்துடன் ஒப்பிடவும்.',
    'రీడింగ్‌లు వేరుగా ఉన్నాయి. ప్యాక్‌తో పోల్చండి.',
  ],
  'error': [
    'Could not complete the request. Try again.',
    'முடிக்க முடியவில்லை. மீண்டும் முயலவும்.',
    'పూర్తి కాలేదు. మళ్లీ ప్రయత్నించండి.',
  ],
  'cameraError': [
    'Camera unavailable. Check camera permission.',
    'கேமரா கிடைக்கவில்லை. அனுமதியைப் பார்க்கவும்.',
    'కెమెరా అందుబాటులో లేదు. అనుమతి చూడండి.',
  ],
  'description': [
    'Ingredient explanation',
    'உட்பொருள் விளக்கம்',
    'పదార్థం వివరణ',
  ],
  'totalSugars': ['Total sugars', 'மொத்த சர்க்கரை', 'మొత్తం చక్కెర'],
  'addedSugars': ['Added sugars', 'சேர்க்கப்பட்ட சர்க்கரை', 'కలిపిన చక్కెర'],
  'energy': ['Energy', 'ஆற்றல்', 'శక్తి'],
  'carbohydrate': ['Carbohydrate', 'கார்போஹைட்ரேட்', 'కార్బోహైడ్రేట్లు'],
  'protein': ['Protein', 'புரதம்', 'ప్రోటీన్'],
  'fat': ['Total fat', 'மொத்த கொழுப்பு', 'మొత్తం కొవ్వు'],
  'sodium': ['Sodium', 'சோடியம்', 'సోడియం'],
};

String wording(String locale, String key) =>
    localized[key]?[switch (locale) {
      'ta-IN' => 1,
      'te-IN' => 2,
      _ => 0,
    }] ??
    key;
