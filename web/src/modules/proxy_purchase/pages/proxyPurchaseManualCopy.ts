export type ManualLang = 'en' | 'bn';

export interface RichTextSegment {
  text: string;
  bold?: boolean;
  italic?: boolean;
  code?: boolean;
  badge?: string;
  icon?: string;
}

export interface ManualListItem {
  segments: RichTextSegment[];
  children?: RichTextSegment[][];
}

export interface ManualSubtopic {
  id: string;
  label: string;
}

export interface CoreRoleCard {
  title: string;
  icon: string;
  iconColor: string;
  boxClass: string;
  subtitle: string;
  points: string[];
}

export interface LifecycleStepCard {
  num: string;
  title: string;
  desc: string;
}

export interface ManualOverviewCopy {
  tocLabel: string;
  subtopics: ManualSubtopic[];
  chapterTitle: string;
  whatIs: {
    heading: string;
    paragraphs: RichTextSegment[][];
  };
  whoFor: {
    heading: string;
    items: RichTextSegment[][];
  };
  rolesHeading: string;
  coreRoles: CoreRoleCard[];
  stepsHeading: string;
  lifecycleSteps: LifecycleStepCard[];
}

export const MANUAL_OVERVIEW_COPY: Record<ManualLang, ManualOverviewCopy> = {
  en: {
    tocLabel: 'Welcome & Core Roles',
    subtopics: [
      { id: 'sub-what', label: 'What is Proxy Purchase?' },
      { id: 'sub-who', label: 'Who is this system for?' },
      { id: 'sub-roles', label: 'The 4 Core Roles' },
      { id: 'sub-steps', label: 'How One Order Travels' },
    ],
    chapterTitle: "Welcome: What Is Proxy Purchase, Who It's For & Core Roles",
    whatIs: {
      heading: 'What is Proxy Purchase?',
      paragraphs: [
        [
          {
            text: 'Imagine you live in Bangladesh and want to buy a jacket from Zara UK or a hoodie from H&M US. Normally, you cannot order it yourself because you need an international card, a home address abroad, and a way to bring the parcel to Bangladesh.',
          },
        ],
        [
          { text: 'Proxy Purchase', bold: true },
          { text: ' solves this. A ' },
          { text: 'Customer', bold: true },
          { text: ' sends the product link, our ' },
          { text: 'Supplier', bold: true },
          { text: ' abroad buys it from the foreign website, sends it to Bangladesh by ' },
          { text: 'Cargo', bold: true },
          { text: ', and the ' },
          { text: 'App Tenant', bold: true },
          { text: ' (our Dhaka office team) packs and delivers it to the Customer for ' },
          { text: 'Taka (BDT)', bold: true },
          {
            text: '. This system tracks every item from start to finish so nothing gets lost and every Taka is clear.',
          },
        ],
      ],
    },
    whoFor: {
      heading: 'Who is this system for?',
      items: [
        [
          { text: 'Customers', bold: true },
          { text: ' in Bangladesh who want to buy real products from foreign online stores and pay in Taka.' },
        ],
        [
          { text: 'Suppliers', bold: true },
          {
            text: ' (UK / US / EU partners) who order from those websites, receive the delivery boxes, and hand them over to Cargo.',
          },
        ],
        [
          { text: 'App Tenant', bold: true },
          {
            text: ' (the Brandwala BD team) who manages requests, prepares shopping carts, solves any store or delivery problems, tracks flights, packs customer packages, and handles all bills.',
          },
        ],
      ],
    },
    rolesHeading: 'The 4 Core Roles (Who Does What)',
    coreRoles: [
      {
        title: '1. App Tenant (Brandwala / BD Office)',
        icon: 'ph ph-buildings',
        iconColor: 'primary',
        boxClass: 'pp-box-blue',
        subtitle: 'Runs the whole system and can also step in to help Customers or Suppliers.',
        points: [
          'Checks product links, prepares shopping carts, and handles cancellations or store problems (missing, broken, or wrong items).',
          'Tracks Cargo flights, checks boxes when they land in Dhaka, and packs & weighs each Customer package.',
          'Creates all Customer, Supplier, and Cargo bills, records Taka payments, and settles Supplier profit shares.',
        ],
      },
      {
        title: '2. Supplier (UK / US / EU Partner)',
        icon: 'ph ph-shopping-cart',
        iconColor: 'warning',
        boxClass: 'pp-box-amber',
        subtitle: 'Buys items from foreign websites and receives boxes abroad. Only 3 simple jobs:',
        points: [
          'Places the order on the website from the cart App Tenant prepared, and enters the real price, order number, and tracking.',
          'Checks incoming boxes from the store and marks items as Good, Damaged, Wrong Item, or Missing.',
          'Hands over Good items to Cargo. Gets paid back for store costs plus a share of the profit.',
        ],
      },
      {
        title: '3. Customer (Buyer in BD)',
        icon: 'ph ph-user',
        iconColor: 'positive',
        boxClass: 'pp-box-green',
        subtitle: 'Someone in Bangladesh who wants to buy products from abroad.',
        points: [
          'Sends product links, how many pieces they want, and an estimated price.',
          'Can cancel items only while the request is still a Draft (before submitting).',
          'Receives their packed box in Bangladesh and pays in Taka (BDT) for the items and cargo weight.',
        ],
      },
      {
        title: '4. Cargo (Cargo Company)',
        icon: 'ph ph-airplane-tilt',
        iconColor: 'grey-7',
        boxClass: 'pp-box-grey',
        subtitle: 'Flies the boxes from abroad to Bangladesh. Does not log into this app.',
        points: [
          'Has zero system tasks — they never use the app or enter any data.',
          'Receives packed boxes from the Supplier and delivers them to the App Tenant in Bangladesh.',
          'App Tenant records all flight handovers, airport checks, arrival counts, and Cargo bills for them.',
        ],
      },
    ],
    stepsHeading: 'How One Order Travels (6 Simple Steps)',
    lifecycleSteps: [
      {
        num: '1',
        title: 'Customer Requests',
        desc: 'The Customer sends product links and how many pieces they want (or App Tenant imports a list from Excel).',
      },
      {
        num: '2',
        title: 'Cart & Online Order',
        desc: 'App Tenant prepares the store cart. The Supplier checks out, adds the real price, order number, and tracking.',
      },
      {
        num: '3',
        title: 'Box Arrives Abroad',
        desc: 'When the store delivers the box, the Supplier marks each item as Good, Damaged, or Wrong Item.',
      },
      {
        num: '4',
        title: 'Flies to Bangladesh',
        desc: 'Good items are handed to Cargo for a flight, checked at the airport, and counted again when they land in BD.',
      },
      {
        num: '5',
        title: 'Packed & Weighed in BD',
        desc: 'App Tenant gathers all arrived items for one Customer, packs them into one package, and weighs it.',
      },
      {
        num: '6',
        title: 'Billed & Delivered',
        desc: 'The Customer gets their Taka bills (items + cargo weight), pays, and receives their package.',
      },
    ],
  },
  bn: {
    tocLabel: 'স্বাগতম ও মূল ভূমিকাসমূহ',
    subtopics: [
      { id: 'sub-what', label: 'প্রক্সি পারচেজ কী?' },
      { id: 'sub-who', label: 'এই সিস্টেম কাদের জন্য?' },
      { id: 'sub-roles', label: '৪টি মূল ভূমিকা' },
      { id: 'sub-steps', label: 'একটি অর্ডার যেভাবে সম্পন্ন হয়' },
    ],
    chapterTitle: 'স্বাগতম: প্রক্সি পারচেজ কী, কাদের জন্য এবং মূল ভূমিকাসমূহ',
    whatIs: {
      heading: 'প্রক্সি পারচেজ (Proxy Purchase) কী?',
      paragraphs: [
        [
          {
            text: 'ধরুন আপনি বাংলাদেশে থাকেন এবং Zara UK থেকে একটি জ্যাকেট বা H&M US থেকে একটি হুডি কিনতে চান। সাধারণত আপনি নিজে এটি অর্ডার করতে পারবেন না, কারণ এর জন্য আন্তর্জাতিক কার্ড, বিদেশের ঠিকানা এবং বাংলাদেশে পার্সেল আনার মাধ্যম প্রয়োজন।',
          },
        ],
        [
          { text: 'প্রক্সি পারচেজ (Proxy Purchase)', bold: true },
          { text: ' এই সমস্যার সমাধান করে। একজন ' },
          { text: 'কাস্টমার (Customer)', bold: true },
          { text: ' পণ্যের লিংক পাঠান, বিদেশে থাকা আমাদের ' },
          { text: 'সাপ্লায়ার (Supplier)', bold: true },
          { text: ' বিদেশি ওয়েবসাইট থেকে সেটি কিনে ' },
          { text: 'কার্গো (Cargo)', bold: true },
          { text: '-এর মাধ্যমে বাংলাদেশে পাঠান, এবং ' },
          { text: 'অ্যাপ টেন্যান্ট (App Tenant)', bold: true },
          { text: ' (আমাদের ঢাকা অফিস টিম) সেটি প্যাক করে ' },
          { text: 'টাকা (BDT)', bold: true },
          {
            text: '-র বিনিময়ে কাস্টমারের কাছে পৌঁছে দেয়। এই সিস্টেম শুরু থেকে শেষ পর্যন্ত প্রতিটি পণ্যের হিসাব রাখে, যাতে কিছুই হারিয়ে না যায় এবং প্রতিটি টাকার হিসাব স্পষ্ট থাকে।',
          },
        ],
      ],
    },
    whoFor: {
      heading: 'এই সিস্টেম কাদের জন্য?',
      items: [
        [
          { text: 'কাস্টমার (Customers):', bold: true },
          { text: ' বাংলাদেশের ক্রেতারা, যারা বিদেশি অনলাইন স্টোর থেকে আসল পণ্য কিনতে এবং টাকায় পেমেন্ট করতে চান।' },
        ],
        [
          { text: 'সাপ্লায়ার (Suppliers):', bold: true },
          {
            text: ' (UK / US / EU পার্টনার) যারা ওইসব ওয়েবসাইট থেকে অর্ডার করেন, ডেলিভারি বক্স গ্রহণ করেন এবং কার্গোর হাতে তুলে দেন।',
          },
        ],
        [
          { text: 'অ্যাপ টেন্যান্ট (App Tenant):', bold: true },
          {
            text: ' (Brandwala BD টিম) যারা রিকোয়েস্ট পরিচালনা করেন, শপিং কার্ট তৈরি করেন, স্টোর বা ডেলিভারির যেকোনো সমস্যা সমাধান করেন, ফ্লাইট ট্র্যাক করেন, কাস্টমারের প্যাকেজ প্যাক করেন এবং সব বিল পরিচালনা করেন।',
          },
        ],
      ],
    },
    rolesHeading: '৪টি মূল ভূমিকা (কে কী কাজ করেন)',
    coreRoles: [
      {
        title: '১. অ্যাপ টেন্যান্ট (Brandwala / ঢাকা অফিস)',
        icon: 'ph ph-buildings',
        iconColor: 'primary',
        boxClass: 'pp-box-blue',
        subtitle: 'পুরো সিস্টেম পরিচালনা করেন এবং প্রয়োজনে কাস্টমার বা সাপ্লায়ারকে সাহায্য করেন।',
        points: [
          'পণ্যের লিংক যাচাই করেন, শপিং কার্ট প্রস্তুত করেন এবং অর্ডার বাতিল বা স্টোরের সমস্যা (মিসিং, ভাঙা বা ভুল পণ্য) সমাধান করেন।',
          'কার্গো ফ্লাইট ট্র্যাক করেন, ঢাকায় বক্স পৌঁছানোর পর সেগুলো যাচাই করেন এবং প্রতিটি কাস্টমারের প্যাকেজ প্যাক ও ওজন করেন।',
          'কাস্টমার, সাপ্লায়ার ও কার্গোর সব বিল তৈরি করেন, টাকার পেমেন্ট রেকর্ড করেন এবং সাপ্লায়ারের লভ্যাংশ হিসাব চূড়ান্ত করেন।',
        ],
      },
      {
        title: '২. সাপ্লায়ার (UK / US / EU পার্টনার)',
        icon: 'ph ph-shopping-cart',
        iconColor: 'warning',
        boxClass: 'pp-box-amber',
        subtitle: 'বিদেশি ওয়েবসাইট থেকে পণ্য কেনেন এবং বিদেশে বক্স রিসিভ করেন। মাত্র ৩টি সহজ কাজ:',
        points: [
          'অ্যাপ টেন্যান্টের তৈরি করা কার্ট থেকে ওয়েবসাইটে অর্ডার করেন এবং আসল দাম, অর্ডার নম্বর ও ট্র্যাকিং নম্বর যোগ করেন।',
          'স্টোর থেকে আসা বক্স পরীক্ষা করেন এবং প্রতিটি পণ্যকে Good, Damaged, Wrong Item বা Missing হিসেবে চিহ্নিত করেন।',
          'ভালো (Good) পণ্যগুলো কার্গোর হাতে তুলে দেন। স্টোরের খরচ ফেরত পান এবং পাশাপাশি লভ্যাংশের একটি অংশ পান।',
        ],
      },
      {
        title: '৩. কাস্টমার (বাংলাদেশের ক্রেতা)',
        icon: 'ph ph-user',
        iconColor: 'positive',
        boxClass: 'pp-box-green',
        subtitle: 'বাংলাদেশে থাকা কেউ, যিনি বিদেশ থেকে পণ্য কিনতে চান।',
        points: [
          'পণ্যের লিংক, কয়টি পিস লাগবে এবং আনুমানিক মূল্য পাঠান।',
          'রিকোয়েস্টটি Draft অবস্থায় থাকা পর্যন্তই কেবল আইটেম বাতিল করতে পারেন (সাবমিট করার আগে)।',
          'বাংলাদেশে তাদের প্যাক করা বক্স বুঝে পান এবং পণ্য ও কার্গো ওজনের জন্য টাকায় (BDT) পেমেন্ট করেন।',
        ],
      },
      {
        title: '৪. কার্গো (Cargo Company)',
        icon: 'ph ph-airplane-tilt',
        iconColor: 'grey-7',
        boxClass: 'pp-box-grey',
        subtitle: 'বিদেশ থেকে বাংলাদেশে বক্স উড়িয়ে নিয়ে আসে। তারা এই অ্যাপে লগইন করে না।',
        points: [
          'তাদের কোনো সিস্টেম টাস্ক নেই — তারা কখনোই অ্যাপ ব্যবহার করে না বা কোনো ডেটা এন্ট্রি করে না।',
          'সাপ্লায়ারের কাছ থেকে প্যাক করা বক্স গ্রহণ করে বাংলাদেশে অ্যাপ টেন্যান্টের কাছে পৌঁছে দেয়।',
          'অ্যাপ টেন্যান্ট তাদের সব ফ্লাইট হ্যান্ডওভার, এয়ারপোর্ট চেক, আগমন সংখ্যা এবং কার্গো বিল রেকর্ড করেন।',
        ],
      },
    ],
    stepsHeading: 'একটি অর্ডার যেভাবে সম্পন্ন হয় (৬টি সহজ ধাপ)',
    lifecycleSteps: [
      {
        num: '১',
        title: 'কাস্টমার রিকোয়েস্ট',
        desc: 'কাস্টমার পণ্যের লিংক এবং কয়টি পিস লাগবে তা পাঠান (অথবা অ্যাপ টেন্যান্ট Excel থেকে তালিকা ইম্পোর্ট করেন)।',
      },
      {
        num: '২',
        title: 'কার্ট ও অনলাইন অর্ডার',
        desc: 'অ্যাপ টেন্যান্ট স্টোর কার্ট প্রস্তুত করেন। সাপ্লায়ার চেকআউট করেন এবং আসল দাম, অর্ডার নম্বর ও ট্র্যাকিং যোগ করেন।',
      },
      {
        num: '৩',
        title: 'বিদেশে বক্স পৌঁছায়',
        desc: 'স্টোর বক্স ডেলিভারি দিলে সাপ্লায়ার প্রতিটি পণ্যকে Good, Damaged বা Wrong Item হিসেবে মার্ক করেন।',
      },
      {
        num: '৪',
        title: 'বাংলাদেশে ফ্লাইট',
        desc: 'ভালো পণ্যগুলো ফ্লাইটের জন্য কার্গোতে দেওয়া হয়, এয়ারপোর্টে চেক হয় এবং বাংলাদেশে পৌঁছানোর পর আবার গণনা করা হয়।',
      },
      {
        num: '৫',
        title: 'ঢাকায় প্যাক ও ওজন',
        desc: 'অ্যাপ টেন্যান্ট একজন কাস্টমারের সব আসা পণ্য একসাথে করেন, একটি প্যাকেজে প্যাক করেন এবং ওজন মাপেন।',
      },
      {
        num: '৬',
        title: 'বিল ও ডেলিভারি',
        desc: 'কাস্টমার তার টাকার বিল (পণ্য + কার্গো ওজন) পান, পেমেন্ট করেন এবং নিজের প্যাকেজ বুঝে নেন।',
      },
    ],
  },
};

export interface ManualRequestCopy {
  tocLabel: string;
  subtopics: ManualSubtopic[];
  chapterTitle: string;
  intro: RichTextSegment[];
  subCustomer: {
    heading: string;
    steps: ManualListItem[];
  };
  subTenant: {
    heading: string;
    intro: RichTextSegment[];
    steps: ManualListItem[];
  };
  subExcel: {
    heading: string;
    intro: RichTextSegment[];
    steps: ManualListItem[];
  };
  subNext: {
    heading: string;
    items: RichTextSegment[][];
  };
}

export const MANUAL_REQUEST_COPY: Record<ManualLang, ManualRequestCopy> = {
  en: {
    tocLabel: '1. Step 1: Creating a Request',
    subtopics: [
      { id: 'sub-req-customer', label: '1.1 Customer Creates a Request' },
      { id: 'sub-req-tenant', label: '1.2 App Tenant Creates for Customer' },
      { id: 'sub-req-excel', label: '1.3 Bulk Import with Excel' },
      { id: 'sub-req-next', label: '1.4 What Happens Next?' },
    ],
    chapterTitle: '1. Step 1: Creating a Request',
    intro: [
      { text: 'Every order starts with a ' },
      { text: 'Request', bold: true },
      { text: '. A Request is simply a shopping list of items a ' },
      { text: 'Customer', bold: true },
      { text: ' wants to buy from abroad. Either the ' },
      { text: 'Customer', bold: true },
      { text: ' can create it themselves, or the ' },
      { text: 'App Tenant', bold: true },
      { text: ' can create it for them.' },
    ],
    subCustomer: {
      heading: '1.1 Customer: Create & Submit a Request',
      steps: [
        {
          segments: [
            { text: 'Open the ' },
            { text: 'Requests', bold: true },
            { text: ' tab and click ' },
            { text: 'Add request', bold: true },
            { text: '. This opens a new ' },
            { text: 'Draft', bold: true },
            { text: ' request (only you can see it while it is a Draft).' },
          ],
        },
        {
          segments: [
            { text: 'Click ' },
            { text: 'Add item', bold: true },
            { text: ' to add your first product, then fill in:' },
          ],
          children: [
            [
              { text: 'Product URL', bold: true },
              { text: ' ' },
              { text: '(Required)', italic: true },
              { text: ' — Copy and paste the exact website link of the product (for example, from Zara UK or H&M US).' },
            ],
            [
              { text: 'Quantity', bold: true },
              { text: ' ' },
              { text: '(Required)', italic: true },
              { text: ' — Type how many pieces you want (1, 2, 3, etc.).' },
            ],
            [
              { text: 'Description', bold: true },
              { text: ' ' },
              { text: '(Optional, very helpful)', italic: true },
              { text: ' — Write the ' },
              { text: 'size', bold: true },
              { text: ', ' },
              { text: 'color', bold: true },
              { text: ', ' },
              { text: 'barcode / SKU', bold: true },
              { text: ', or any special note so the team buys the exact item you want.' },
            ],
          ],
        },
        {
          segments: [
            { text: 'Click ' },
            { text: 'Add', bold: true },
            { text: '. Repeat ' },
            { text: 'Add item', bold: true },
            { text: ' for every other product you want in this request.' },
          ],
        },
        {
          segments: [
            { text: '(Optional)', italic: true },
            { text: ' Click ' },
            { text: 'Instructions', bold: true },
            { text: ' at the top if you want to leave a note for a specific store (for example: "please use promo code SAVE10" or "ask for a gift box").' },
          ],
        },
        {
          segments: [
            { text: 'Check your list carefully. While the request is still in ' },
            { text: 'Draft', bold: true },
            { text: ', you can edit items, remove an item, or delete the whole Draft.' },
          ],
        },
        {
          segments: [
            { text: 'When everything looks right, click the ' },
            { text: 'Request', bold: true },
            { text: ' button and confirm ' },
            { text: 'Submit request?', bold: true },
            { text: '. Your request status changes from ' },
            { text: 'Draft', bold: true },
            { text: ' to ' },
            { text: 'Requested', bold: true },
            { text: '.' },
          ],
        },
      ],
    },
    subTenant: {
      heading: '1.2 App Tenant: Create a Request on Behalf of a Customer',
      intro: [
        { text: 'Sometimes a Customer sends product links on WhatsApp, Messenger, or by phone instead of typing them in the app. In that case, the ' },
        { text: 'App Tenant', bold: true },
        { text: ' can create the request for them:' },
      ],
      steps: [
        {
          segments: [
            { text: 'Go to the ' },
            { text: 'Requests', bold: true },
            { text: ' tab in Proxy Purchase and click ' },
            { text: 'New request', bold: true },
            { text: '.' },
          ],
        },
        {
          segments: [
            { text: 'Select the ' },
            { text: 'Customer', bold: true },
            { text: ' (Customer group) from the dropdown list and click ' },
            { text: 'Create request', bold: true },
            { text: '.' },
          ],
        },
        {
          segments: [
            { text: 'Click ' },
            { text: 'Add item', bold: true },
            { text: ' on that request (or filter by that request in ' },
            { text: 'Order lines', bold: true },
            { text: ' and click ' },
            { text: 'Add item', bold: true },
            { text: ' in the top bar) to enter the ' },
            { text: 'Product URL', bold: true },
            { text: ', ' },
            { text: 'Quantity', bold: true },
            { text: ', and ' },
            { text: 'Description', bold: true },
            { text: ' (size, color, barcode, or notes).' },
          ],
        },
      ],
    },
    subExcel: {
      heading: '1.3 Bulk Import Using Excel (.xlsx)',
      intro: [
        { text: 'If a Customer wants to order 10, 20, or 100 items at once, typing them one by one takes too long. The ' },
        { text: 'App Tenant', bold: true },
        { text: ' can upload them all in one go using an Excel file:' },
      ],
      steps: [
        {
          segments: [
            { text: "First, filter by the Customer's request (from the " },
            { text: 'Requests', bold: true },
            { text: ' tab or using ' },
            { text: 'Filter & group', bold: true },
            { text: '). Once a single request is selected, the ' },
            { text: 'Import Excel', bold: true },
            { text: ' button appears in the top bar.' },
          ],
        },
        {
          segments: [
            { text: 'Click ' },
            { text: 'Import Excel', bold: true },
            { text: '.' },
          ],
        },
        {
          segments: [
            { text: 'Not sure how the columns should look? Click ' },
            { text: 'Demo Excel', bold: true },
            { text: ' to download a sample ' },
            { text: '.xlsx', code: true },
            { text: ' file with the exact headers.' },
          ],
        },
        {
          segments: [{ text: 'Fill in your Excel file:' }],
          children: [
            [
              { text: 'Required columns:', bold: true },
              { text: ' ' },
              { text: 'Product URL', bold: true },
              { text: ' and ' },
              { text: 'Quantity', bold: true },
              { text: '.' },
            ],
            [
              { text: 'Optional columns:', bold: true },
              { text: ' ' },
              { text: 'Description', bold: true },
              { text: ' (write size, color, barcode/SKU here), ' },
              { text: 'Product Name', bold: true },
              { text: ', ' },
              { text: 'Unit Price', bold: true },
              { text: ', ' },
              { text: 'Image URL', bold: true },
              { text: ', and ' },
              { text: 'Order Number', bold: true },
              { text: '.' },
            ],
          ],
        },
        {
          segments: [
            { text: 'Select your ' },
            { text: '.xlsx', code: true },
            { text: ' file. The screen immediately checks every row and shows how many rows are ' },
            { text: 'valid', bold: true },
            { text: ' and if any row has a mistake—fix any mistakes or import the valid rows right away.' },
          ],
        },
      ],
    },
    subNext: {
      heading: '1.4 What Happens After Submitting?',
      items: [
        [
          { text: 'Customer edits lock:', bold: true },
          { text: ' Once a Customer clicks ' },
          { text: 'Request', bold: true },
          { text: ' to submit, they can no longer edit or cancel items on their own. If they change their mind, they must ask the ' },
          { text: 'App Tenant', bold: true },
          { text: '.' },
        ],
        [
          { text: 'App Tenant processes it:', bold: true },
          { text: ' All submitted items appear in the ' },
          { text: 'Order lines', bold: true },
          { text: ' table for the ' },
          { text: 'App Tenant', bold: true },
          { text: '. From here, the App Tenant checks the links, adds missing product names/images/prices, prepares the shopping carts, and passes them to the ' },
          { text: 'Supplier', bold: true },
          { text: ' to place the order.' },
        ],
      ],
    },
  },
  bn: {
    tocLabel: '১. ধাপ ১: রিকোয়েস্ট তৈরি করা',
    subtopics: [
      { id: 'sub-req-customer', label: '১.১ কাস্টমার রিকোয়েস্ট তৈরি করেন' },
      { id: 'sub-req-tenant', label: '১.২ অ্যাপ টেন্যান্ট কাস্টমারের পক্ষে তৈরি করেন' },
      { id: 'sub-req-excel', label: '১.৩ Excel দিয়ে বাল্ক ইম্পোর্ট' },
      { id: 'sub-req-next', label: '১.৪ সাবমিট করার পর কী হয়?' },
    ],
    chapterTitle: '১. ধাপ ১: রিকোয়েস্ট তৈরি করা',
    intro: [
      { text: 'প্রতিটি অর্ডার শুরু হয় একটি ' },
      { text: 'রিকোয়েস্ট (Request)', bold: true },
      { text: ' দিয়ে। রিকোয়েস্ট হলো একজন ' },
      { text: 'কাস্টমার (Customer)', bold: true },
      { text: ' বিদেশ থেকে যে পণ্যগুলো কিনতে চান তার একটি শপিং তালিকা। এটি ' },
      { text: 'কাস্টমার', bold: true },
      { text: ' নিজে তৈরি করতে পারেন, অথবা ' },
      { text: 'অ্যাপ টেন্যান্ট (App Tenant)', bold: true },
      { text: ' তার হয়ে তৈরি করে দিতে পারেন।' },
    ],
    subCustomer: {
      heading: '১.১ কাস্টমার: রিকোয়েস্ট তৈরি ও সাবমিট করা',
      steps: [
        {
          segments: [
            { text: 'Requests', bold: true },
            { text: ' ট্যাবে যান এবং ' },
            { text: 'Add request', bold: true },
            { text: ' বাটনে ক্লিক করুন। এতে একটি নতুন ' },
            { text: 'Draft', bold: true },
            { text: ' রিকোয়েস্ট খুলবে (Draft অবস্থায় থাকলে শুধু আপনিই এটি দেখতে পারবেন)।' },
          ],
        },
        {
          segments: [
            { text: 'আপনার প্রথম পণ্য যোগ করতে ' },
            { text: 'Add item', bold: true },
            { text: ' ক্লিক করুন, এরপর নিচের তথ্যগুলো পূরণ করুন:' },
          ],
          children: [
            [
              { text: 'Product URL', bold: true },
              { text: ' ' },
              { text: '(বাধ্যতামূলক)', italic: true },
              { text: ' — পণ্যের সঠিক ওয়েবসাইট লিংক কপি করে পেস্ট করুন (যেমন Zara UK বা H&M US থেকে)।' },
            ],
            [
              { text: 'Quantity', bold: true },
              { text: ' ' },
              { text: '(বাধ্যতামূলক)', italic: true },
              { text: ' — কয়টি পিস চান তা লিখুন (১, ২, ৩ ইত্যাদি)।' },
            ],
            [
              { text: 'Description', bold: true },
              { text: ' ' },
              { text: '(ঐচ্ছিক, তবে খুবই সহায়ক)', italic: true },
              { text: ' — পণ্যের ' },
              { text: 'সাইজ (size)', bold: true },
              { text: ', ' },
              { text: 'রঙ (color)', bold: true },
              { text: ', ' },
              { text: 'বারকোড / SKU', bold: true },
              { text: ' বা কোনো বিশেষ নোট লিখুন, যাতে টিম ঠিক আপনার পছন্দের পণ্যটিই কিনতে পারে।' },
            ],
          ],
        },
        {
          segments: [
            { text: 'Add', bold: true },
            { text: ' বাটনে ক্লিক করুন। এই রিকোয়েস্টে আরও পণ্য যোগ করতে চাইলে প্রতিটির জন্য আবার ' },
            { text: 'Add item', bold: true },
            { text: ' ব্যবহার করুন।' },
          ],
        },
        {
          segments: [
            { text: '(ঐচ্ছিক)', italic: true },
            { text: ' নির্দিষ্ট কোনো স্টোরের জন্য নোট রাখতে চাইলে উপরের ' },
            { text: 'Instructions', bold: true },
            { text: ' বাটনে ক্লিক করুন (যেমন: "SAVE10 প্রোমো কোড ব্যবহার করবেন" বা "গিফট বক্স চাইবেন")।' },
          ],
        },
        {
          segments: [
            { text: 'আপনার তালিকাটি ভালোভাবে যাচাই করুন। রিকোয়েস্টটি ' },
            { text: 'Draft', bold: true },
            { text: ' অবস্থায় থাকা পর্যন্ত আপনি আইটেম এডিট করতে, কোনো আইটেম বাদ দিতে বা পুরো Draft ডিলিট করতে পারবেন।' },
          ],
        },
        {
          segments: [
            { text: 'সবকিছু ঠিক থাকলে ' },
            { text: 'Request', bold: true },
            { text: ' বাটনে ক্লিক করুন এবং ' },
            { text: 'Submit request?', bold: true },
            { text: ' নিশ্চিত করুন। এতে আপনার রিকোয়েস্টের স্ট্যাটাস ' },
            { text: 'Draft', bold: true },
            { text: ' থেকে ' },
            { text: 'Requested', bold: true },
            { text: '-এ পরিবর্তিত হবে।' },
          ],
        },
      ],
    },
    subTenant: {
      heading: '১.২ অ্যাপ টেন্যান্ট: কাস্টমারের পক্ষে রিকোয়েস্ট তৈরি করা',
      intro: [
        { text: 'অনেক সময় কাস্টমার অ্যাপে টাইপ না করে WhatsApp, Messenger বা ফোনে পণ্যের লিংক পাঠান। সেক্ষেত্রে ' },
        { text: 'অ্যাপ টেন্যান্ট (App Tenant)', bold: true },
        { text: ' তার হয়ে রিকোয়েস্ট তৈরি করে দিতে পারেন:' },
      ],
      steps: [
        {
          segments: [
            { text: 'Proxy Purchase-এর ' },
            { text: 'Requests', bold: true },
            { text: ' ট্যাবে যান এবং ' },
            { text: 'New request', bold: true },
            { text: ' ক্লিক করুন।' },
          ],
        },
        {
          segments: [
            { text: 'ড্রপডাউন তালিকা থেকে ' },
            { text: 'Customer', bold: true },
            { text: ' (Customer group) নির্বাচন করুন এবং ' },
            { text: 'Create request', bold: true },
            { text: ' ক্লিক করুন।' },
          ],
        },
        {
          segments: [
            { text: 'সেই রিকোয়েস্টে ' },
            { text: 'Add item', bold: true },
            { text: ' ক্লিক করুন (অথবা ' },
            { text: 'Order lines', bold: true },
            { text: '-এ ওই রিকোয়েস্ট দিয়ে ফিল্টার করে উপরের বার থেকে ' },
            { text: 'Add item', bold: true },
            { text: ' ক্লিক করুন) এবং ' },
            { text: 'Product URL', bold: true },
            { text: ', ' },
            { text: 'Quantity', bold: true },
            { text: ' ও ' },
            { text: 'Description', bold: true },
            { text: ' (সাইজ, রঙ, বারকোড বা নোট) দিন।' },
          ],
        },
      ],
    },
    subExcel: {
      heading: '১.৩ Excel (.xlsx) দিয়ে বাল্ক ইম্পোর্ট',
      intro: [
        { text: 'কোনো কাস্টমার যদি একসাথে ১০, ২০ বা ১০০টি পণ্য অর্ডার করতে চান, তবে একে একে টাইপ করতে অনেক সময় লাগে। ' },
        { text: 'অ্যাপ টেন্যান্ট', bold: true },
        { text: ' Excel ফাইল ব্যবহার করে সবগুলো একসাথে আপলোড করতে পারেন:' },
      ],
      steps: [
        {
          segments: [
            { text: 'প্রথমে কাস্টমারের রিকোয়েস্ট অনুযায়ী ফিল্টার করুন (' },
            { text: 'Requests', bold: true },
            { text: ' ট্যাব থেকে অথবা ' },
            { text: 'Filter & group', bold: true },
            { text: ' ব্যবহার করে)। একটি নির্দিষ্ট রিকোয়েস্ট সিলেক্ট করা হলে উপরের বারে ' },
            { text: 'Import Excel', bold: true },
            { text: ' বাটনটি দেখা যাবে।' },
          ],
        },
        {
          segments: [
            { text: 'Import Excel', bold: true },
            { text: ' বাটনে ক্লিক করুন।' },
          ],
        },
        {
          segments: [
            { text: 'কলামগুলো কেমন হবে তা নিয়ে নিশ্চিত না হলে ' },
            { text: 'Demo Excel', bold: true },
            { text: ' ক্লিক করে সঠিক হেডারসহ একটি নমুনা ' },
            { text: '.xlsx', code: true },
            { text: ' ফাইল ডাউনলোড করুন।' },
          ],
        },
        {
          segments: [{ text: 'আপনার Excel ফাইলটি পূরণ করুন:' }],
          children: [
            [
              { text: 'বাধ্যতামূলক কলাম:', bold: true },
              { text: ' ' },
              { text: 'Product URL', bold: true },
              { text: ' এবং ' },
              { text: 'Quantity', bold: true },
              { text: '।' },
            ],
            [
              { text: 'ঐচ্ছিক কলাম:', bold: true },
              { text: ' ' },
              { text: 'Description', bold: true },
              { text: ' (এখানে সাইজ, রঙ, বারকোড/SKU লিখুন), ' },
              { text: 'Product Name', bold: true },
              { text: ', ' },
              { text: 'Unit Price', bold: true },
              { text: ', ' },
              { text: 'Image URL', bold: true },
              { text: ' এবং ' },
              { text: 'Order Number', bold: true },
              { text: '।' },
            ],
          ],
        },
        {
          segments: [
            { text: 'আপনার ' },
            { text: '.xlsx', code: true },
            { text: ' ফাইলটি সিলেক্ট করুন। স্ক্রিন সাথে সাথে প্রতিটি সারি যাচাই করে দেখাবে কতগুলো সারি ' },
            { text: 'সঠিক (valid)', bold: true },
            { text: ' এবং কোনো সারিতে ভুল আছে কি না — ভুল থাকলে তা ঠিক করুন অথবা সঠিক সারিগুলো সরাসরি ইম্পোর্ট করুন।' },
          ],
        },
      ],
    },
    subNext: {
      heading: '১.৪ সাবমিট করার পর কী হয়?',
      items: [
        [
          { text: 'কাস্টমারের এডিট লক হয়:', bold: true },
          { text: ' কাস্টমার একবার ' },
          { text: 'Request', bold: true },
          { text: ' বাটনে ক্লিক করে সাবমিট করলে তিনি নিজে আর কোনো আইটেম এডিট বা বাতিল করতে পারবেন না। সিদ্ধান্ত বদলালে তাকে ' },
          { text: 'অ্যাপ টেন্যান্ট', bold: true },
          { text: '-কে জানাতে হবে।' },
        ],
        [
          { text: 'অ্যাপ টেন্যান্ট প্রসেস করেন:', bold: true },
          { text: ' সাবমিট করা সব আইটেম ' },
          { text: 'অ্যাপ টেন্যান্ট', bold: true },
          { text: '-এর জন্য ' },
          { text: 'Order lines', bold: true },
          { text: ' টেবিলে চলে আসে। এখান থেকে অ্যাপ টেন্যান্ট লিংকগুলো যাচাই করেন, বাদ পড়া পণ্যের নাম/ছবি/দাম যোগ করেন, শপিং কার্ট প্রস্তুত করেন এবং অর্ডার করার জন্য ' },
          { text: 'সাপ্লায়ার (Supplier)', bold: true },
          { text: '-এর কাছে পাঠান।' },
        ],
      ],
    },
  },
};

export interface ManualEnrichCartCopy {
  tocLabel: string;
  subtopics: ManualSubtopic[];
  chapterTitle: string;
  intro: RichTextSegment[];
  subReview: {
    heading: string;
    steps: ManualListItem[];
  };
  subDetails: {
    heading: string;
    steps: ManualListItem[];
  };
  subSupplier: {
    heading: string;
    steps: ManualListItem[];
  };
  subCart: {
    heading: string;
    intro: RichTextSegment[];
    steps: ManualListItem[];
    note: RichTextSegment[];
  };
}

export const MANUAL_ENRICH_CART_COPY: Record<ManualLang, ManualEnrichCartCopy> = {
  en: {
    tocLabel: '2. Step 2: Item Details, Supplier & Cart',
    subtopics: [
      { id: 'sub-ec-review', label: '2.1 Check Links & Notes' },
      { id: 'sub-ec-details', label: '2.2 Update Name, Image & Price' },
      { id: 'sub-ec-supplier', label: '2.3 Assign a Supplier' },
      { id: 'sub-ec-cart', label: '2.4 Mark as Added to Cart' },
    ],
    chapterTitle: '2. Step 2: Item Details, Supplier & Cart',
    intro: [
      { text: 'After a Customer submits a Request, the ' },
      { text: 'App Tenant', bold: true },
      { text: ' prepares each item so the ' },
      { text: 'Supplier', bold: true },
      { text: ' has everything ready to buy. This means checking the link, filling in the product details, assigning a Supplier, and marking it as added to the store cart.' },
    ],
    subReview: {
      heading: '2.1 Check the Product Link & Customer Notes',
      steps: [
        {
          segments: [
            { text: 'Open ' },
            { text: 'Order lines', bold: true },
            { text: ' in Proxy Purchase.' },
          ],
        },
        {
          segments: [{ text: 'Click the product link on the row to open the store website in a new tab.' }],
        },
        {
          segments: [
            { text: 'Click ' },
            { text: 'Additional info', bold: true },
            { text: " on the row to read the Customer's " },
            { text: 'Description', bold: true },
            { text: ' (size, color, barcode / SKU) and any store ' },
            { text: 'Instructions', bold: true },
            { text: ' (like promo codes).' },
          ],
        },
      ],
    },
    subDetails: {
      heading: '2.2 Update Product Name, Image, Price & Currency',
      steps: [
        {
          segments: [
            { text: 'Click the ' },
            { text: 'Product', bold: true },
            { text: ' cell on any row to open the ' },
            { text: 'Edit order line', bold: true },
            { text: ' drawer.' },
          ],
        },
        {
          segments: [{ text: 'Fill in the item details from the store website:' }],
          children: [
            [
              { text: 'Product name', bold: true },
              { text: ' — Type a clear name (for example, ' },
              { text: 'Zara Wool Jacket', italic: true },
              { text: ') so everyone can recognize it easily.' },
            ],
            [
              { text: 'Image URL', bold: true },
              { text: " — Paste the product's photo link so the picture shows up in the table." },
            ],
            [
              { text: 'Customer order unit price', bold: true },
              { text: ' — Type the website price for 1 piece.' },
            ],
          ],
        },
        {
          segments: [
            { text: 'Click ' },
            { text: 'Save', bold: true },
            { text: '.' },
          ],
        },
        {
          segments: [
            { text: 'To set or change the store currency (like ' },
            { text: 'GBP', bold: true },
            { text: ', ' },
            { text: 'USD', bold: true },
            { text: ', or ' },
            { text: 'EUR', bold: true },
            { text: '), pick it directly from the ' },
            { text: 'Currency', bold: true },
            { text: ' dropdown on the row.' },
          ],
        },
      ],
    },
    subSupplier: {
      heading: '2.3 Assign a Supplier (So They Can See What to Order)',
      steps: [
        {
          segments: [
            { text: 'Pick the ' },
            { text: 'Supplier', bold: true },
            { text: ' directly from the ' },
            { text: 'Supplier', bold: true },
            { text: ' dropdown on the row (or inside ' },
            { text: 'Edit order line → Supplier group', bold: true },
            { text: ').' },
          ],
        },
        {
          segments: [
            { text: 'Why this matters:', bold: true },
            { text: ' Each ' },
            { text: 'Supplier', bold: true },
            { text: " only sees items assigned to them. Until you assign a Supplier, the item will not appear in their portal, so they won't know they need to buy it!" },
          ],
        },
      ],
    },
    subCart: {
      heading: '2.4 Record That It Is Added to Cart',
      intro: [
        { text: 'Once the ' },
        { text: 'App Tenant', bold: true },
        { text: " adds the item to the store's shopping cart on the website, record it in the app:" },
      ],
      steps: [
        {
          segments: [
            { text: 'Quick way:', bold: true },
            { text: ' Type the quantity into the ' },
            { text: 'Cart', bold: true },
            { text: ' box right on the table row, then press ' },
            { text: 'Enter', bold: true },
            { text: ' or click outside to save.' },
          ],
        },
        {
          segments: [
            { text: 'Drawer way:', bold: true },
            { text: ' Open ' },
            { text: 'Edit order line', bold: true },
            { text: ', type the ' },
            { text: 'Cart quantity', bold: true },
            { text: ', and click ' },
            { text: 'Save', bold: true },
            { text: '.' },
          ],
        },
      ],
      note: [
        { text: 'What this tells the Supplier:', bold: true },
        { text: ' Filling in ' },
        { text: 'Cart', bold: true },
        { text: ' lets the ' },
        { text: 'Supplier', bold: true },
        { text: ' know ' },
        { text: '"This item is already in the cart and ready for you to pay and check out!"', italic: true },
      ],
    },
  },
  bn: {
    tocLabel: '২. ধাপ ২: পণ্যের বিবরণ, সাপ্লায়ার ও কার্ট',
    subtopics: [
      { id: 'sub-ec-review', label: '২.১ লিংক ও নোট যাচাই' },
      { id: 'sub-ec-details', label: '২.২ নাম, ছবি ও দাম আপডেট' },
      { id: 'sub-ec-supplier', label: '২.৩ সাপ্লায়ার নির্ধারণ' },
      { id: 'sub-ec-cart', label: '২.৪ কার্টে যোগ করা মার্ক করা' },
    ],
    chapterTitle: '২. ধাপ ২: পণ্যের বিবরণ, সাপ্লায়ার ও কার্ট',
    intro: [
      { text: 'কাস্টমার রিকোয়েস্ট সাবমিট করার পর ' },
      { text: 'অ্যাপ টেন্যান্ট (App Tenant)', bold: true },
      { text: ' প্রতিটি পণ্য প্রস্তুত করেন যাতে ' },
      { text: 'সাপ্লায়ার (Supplier)', bold: true },
      { text: ' সহজেই সেগুলো কিনতে পারেন। এর মধ্যে রয়েছে লিংক যাচাই করা, পণ্যের বিবরণ পূরণ করা, সাপ্লায়ার নির্ধারণ করা এবং স্টোরের কার্টে যোগ করা হয়েছে বলে মার্ক করা।' },
    ],
    subReview: {
      heading: '২.১ পণ্যের লিংক ও কাস্টমারের নোট যাচাই করা',
      steps: [
        {
          segments: [
            { text: 'Proxy Purchase-এ ' },
            { text: 'Order lines', bold: true },
            { text: ' খুলুন।' },
          ],
        },
        {
          segments: [{ text: 'নতুন ট্যাবে স্টোরের ওয়েবসাইট খুলতে সারির পণ্যের লিংকে ক্লিক করুন।' }],
        },
        {
          segments: [
            { text: 'সারিতে ' },
            { text: 'Additional info', bold: true },
            { text: ' ক্লিক করে কাস্টমারের ' },
            { text: 'Description', bold: true },
            { text: ' (সাইজ, রঙ, বারকোড / SKU) এবং স্টোরের কোনো ' },
            { text: 'Instructions', bold: true },
            { text: ' (যেমন প্রোমো কোড) থাকলে তা পড়ে নিন।' },
          ],
        },
      ],
    },
    subDetails: {
      heading: '২.২ পণ্যের নাম, ছবি, দাম ও মুদ্রা (Currency) আপডেট করা',
      steps: [
        {
          segments: [
            { text: 'Edit order line', bold: true },
            { text: ' ড্রয়ার খুলতে যেকোনো সারির ' },
            { text: 'Product', bold: true },
            { text: ' সেলে ক্লিক করুন।' },
          ],
        },
        {
          segments: [{ text: 'স্টোরের ওয়েবসাইট থেকে পণ্যের তথ্যগুলো পূরণ করুন:' }],
          children: [
            [
              { text: 'Product name', bold: true },
              { text: ' — একটি স্পষ্ট নাম লিখুন (যেমন ' },
              { text: 'Zara Wool Jacket', italic: true },
              { text: '), যাতে সবাই সহজে চিনতে পারে।' },
            ],
            [
              { text: 'Image URL', bold: true },
              { text: ' — পণ্যের ছবির লিংক পেস্ট করুন, যাতে টেবিলে ছবিটি দেখা যায়।' },
            ],
            [
              { text: 'Customer order unit price', bold: true },
              { text: ' — ওয়েবসাইটে ১ পিসের দাম লিখুন।' },
            ],
          ],
        },
        {
          segments: [
            { text: 'Save', bold: true },
            { text: ' বাটনে ক্লিক করুন।' },
          ],
        },
        {
          segments: [
            { text: 'স্টোরের মুদ্রা (যেমন ' },
            { text: 'GBP', bold: true },
            { text: ', ' },
            { text: 'USD', bold: true },
            { text: ' বা ' },
            { text: 'EUR', bold: true },
            { text: ') সেট বা পরিবর্তন করতে সরাসরি সারির ' },
            { text: 'Currency', bold: true },
            { text: ' ড্রপডাউন থেকে নির্বাচন করুন।' },
          ],
        },
      ],
    },
    subSupplier: {
      heading: '২.৩ সাপ্লায়ার নির্ধারণ করা (যাতে তারা দেখতে পান কী অর্ডার করতে হবে)',
      steps: [
        {
          segments: [
            { text: 'সরাসরি সারির ' },
            { text: 'Supplier', bold: true },
            { text: ' ড্রপডাউন থেকে (অথবা ' },
            { text: 'Edit order line → Supplier group', bold: true },
            { text: '-এর ভেতর থেকে) ' },
            { text: 'Supplier', bold: true },
            { text: ' নির্বাচন করুন।' },
          ],
        },
        {
          segments: [
            { text: 'এটি কেন জরুরি:', bold: true },
            { text: ' প্রতিটি ' },
            { text: 'সাপ্লায়ার', bold: true },
            { text: ' কেবল তাদের নামে নির্ধারিত আইটেমগুলোই দেখতে পান। আপনি সাপ্লায়ার নির্ধারণ না করা পর্যন্ত আইটেমটি তাদের পোর্টালে দেখা যাবে না, ফলে তারা জানতেই পারবেন না যে এটি কিনতে হবে!' },
          ],
        },
      ],
    },
    subCart: {
      heading: '২.৪ কার্টে যোগ করা হয়েছে বলে রেকর্ড করা',
      intro: [
        { text: 'অ্যাপ টেন্যান্ট', bold: true },
        { text: ' ওয়েবসাইটে স্টোরের শপিং কার্টে পণ্যটি যোগ করার পর অ্যাপে তা রেকর্ড করুন:' },
      ],
      steps: [
        {
          segments: [
            { text: 'সহজ উপায়:', bold: true },
            { text: ' সরাসরি টেবিলের সারিতে থাকা ' },
            { text: 'Cart', bold: true },
            { text: ' বক্সে পরিমাণ (quantity) লিখুন, তারপর সেভ করতে ' },
            { text: 'Enter', bold: true },
            { text: ' চাপুন বা বাইরে ক্লিক করুন।' },
          ],
        },
        {
          segments: [
            { text: 'ড্রয়ার উপায়:', bold: true },
            { text: ' ' },
            { text: 'Edit order line', bold: true },
            { text: ' খুলুন, ' },
            { text: 'Cart quantity', bold: true },
            { text: ' লিখুন এবং ' },
            { text: 'Save', bold: true },
            { text: ' ক্লিক করুন।' },
          ],
        },
      ],
      note: [
        { text: 'সাপ্লায়ার এতে কী বুঝতে পারেন:', bold: true },
        { text: ' ' },
        { text: 'Cart', bold: true },
        { text: ' পূরণ করলে ' },
        { text: 'সাপ্লায়ার', bold: true },
        { text: ' বুঝতে পারেন যে ' },
        { text: '"এই পণ্যটি ইতিমধ্যে কার্টে আছে এবং আপনি এখন পেমেন্ট করে চেকআউট করতে পারেন!"', italic: true },
      ],
    },
  },
};

export interface ManualPlaceOrderCopy {
  tocLabel: string;
  subtopics: ManualSubtopic[];
  chapterTitle: string;
  intro: RichTextSegment[];
  subSupplier: {
    heading: string;
    steps: ManualListItem[];
  };
  subTenant: {
    heading: string;
    intro: RichTextSegment[];
    steps: ManualListItem[];
  };
  subSplit: {
    heading: string;
    intro: RichTextSegment[];
    items: RichTextSegment[][];
  };
}

export const MANUAL_PLACE_ORDER_COPY: Record<ManualLang, ManualPlaceOrderCopy> = {
  en: {
    tocLabel: '3. Step 3: Placing the Order',
    subtopics: [
      { id: 'sub-po-supplier', label: '3.1 Supplier Marks Ordered' },
      { id: 'sub-po-tenant', label: '3.2 App Tenant Marks Ordered' },
      { id: 'sub-po-split', label: '3.3 Partial Orders & Split Batches' },
    ],
    chapterTitle: '3. Step 3: Placing the Order (Marking Ordered)',
    intro: [
      { text: 'Once an item is assigned to a ' },
      { text: 'Supplier', bold: true },
      { text: ' and added to the cart, it is time to buy it from the store website and mark it as ' },
      { text: 'Ordered', bold: true },
      { text: '. Either the ' },
      { text: 'Supplier', bold: true },
      { text: ' or the ' },
      { text: 'App Tenant', bold: true },
      { text: ' staff can record this.' },
    ],
    subSupplier: {
      heading: '3.1 Supplier Places the Order & Marks Ordered',
      steps: [
        {
          segments: [
            { text: 'The ' },
            { text: 'Supplier', bold: true },
            { text: ' opens their portal and sees only the items assigned to them.' },
          ],
        },
        {
          segments: [{ text: 'They check out the ready cart on the store website and pay for the order.' }],
        },
        {
          segments: [
            { text: 'Back in the app, the ' },
            { text: 'Supplier', bold: true },
            { text: ' updates the row with:' },
          ],
          children: [
            [
              { text: 'Ordered', bold: true },
              { text: ' quantity — how many pieces were actually bought.' },
            ],
            [
              { text: 'Order # (Store Order ID)', bold: true },
              { text: " — the store's order number (for example, " },
              { text: '#ZR-9001', code: true },
              { text: '). ' },
              { text: 'Always enter this carefully', bold: true },
              { text: ' because Step 4 creates Store AP Bills based on this Order #.' },
            ],
            [
              { text: 'Tracking URL / Tracking ID', bold: true },
              { text: ' — optional at checkout; add it as soon as the store ships the box.' },
            ],
          ],
        },
      ],
    },
    subTenant: {
      heading: '3.2 App Tenant Marks Ordered on Behalf of Supplier',
      intro: [
        { text: 'If a Supplier is busy or sends the order screenshot on WhatsApp instead of updating the portal themselves, the ' },
        { text: 'App Tenant', bold: true },
        { text: ' staff can record it for them:' },
      ],
      steps: [
        {
          segments: [
            { text: 'In ' },
            { text: 'Order lines', bold: true },
            { text: ', enter the ' },
            { text: 'Ordered', bold: true },
            { text: ' quantity, ' },
            { text: 'Order # (Store Order ID)', bold: true },
            { text: ', and ' },
            { text: 'Tracking', bold: true },
            { text: ' directly in the row cells (or open ' },
            { text: 'Edit order line', bold: true },
            { text: ').' },
          ],
        },
        {
          segments: [
            { text: 'Make sure the item status is ' },
            { text: 'Processing', bold: true },
            { text: ', and check that the ' },
            { text: 'Supplier', bold: true },
            { text: ' and actual price match what was bought before saving.' },
          ],
        },
      ],
    },
    subSplit: {
      heading: '3.3 What If Only Part of the Request Was Ordered?',
      intro: [
        { text: 'Sometimes a Customer asks for ' },
        { text: '4 pieces', bold: true },
        { text: ', but the store only has ' },
        { text: '2', bold: true },
        { text: ' in stock (or you buy 2 from one order and 2 from another).' },
      ],
      items: [
        [
          { text: 'Just enter ' },
          { text: '2', bold: true },
          { text: ' in ' },
          { text: 'Ordered', bold: true },
          { text: '.' },
        ],
        [
          { text: 'The system automatically shows ' },
          { text: '2', bold: true },
          { text: ' as waiting to arrive from the store, and keeps the other ' },
          { text: '2', bold: true },
          { text: ' as ' },
          { text: 'Unplaced', bold: true },
          { text: ' so you know 2 are still left to buy or cancel.' },
        ],
      ],
    },
  },
  bn: {
    tocLabel: '৩. ধাপ ৩: অর্ডার প্লেস করা',
    subtopics: [
      { id: 'sub-po-supplier', label: '৩.১ সাপ্লায়ার অর্ডার মার্ক করেন' },
      { id: 'sub-po-tenant', label: '৩.২ অ্যাপ টেন্যান্ট অর্ডার মার্ক করেন' },
      { id: 'sub-po-split', label: '৩.৩ আংশিক অর্ডার ও বিভক্ত ব্যাচ' },
    ],
    chapterTitle: '৩. ধাপ ৩: অর্ডার প্লেস করা (Ordered মার্ক করা)',
    intro: [
      { text: 'কোনো পণ্য ' },
      { text: 'সাপ্লায়ার (Supplier)', bold: true },
      { text: '-এর নামে নির্ধারিত হয়ে কার্টে যোগ হওয়ার পর, স্টোরের ওয়েবসাইট থেকে সেটি কিনে ' },
      { text: 'Ordered', bold: true },
      { text: ' হিসেবে মার্ক করার সময় আসে। ' },
      { text: 'সাপ্লায়ার', bold: true },
      { text: ' অথবা ' },
      { text: 'অ্যাপ টেন্যান্ট (App Tenant)', bold: true },
      { text: ' স্টাফ—যে কেউ এটি রেকর্ড করতে পারেন।' },
    ],
    subSupplier: {
      heading: '৩.১ সাপ্লায়ার অর্ডার প্লেস করেন ও Ordered মার্ক করেন',
      steps: [
        {
          segments: [
            { text: 'সাপ্লায়ার', bold: true },
            { text: ' তার পোর্টাল খুললে কেবল তার নামে নির্ধারিত আইটেমগুলোই দেখতে পান।' },
          ],
        },
        {
          segments: [{ text: 'তারা স্টোরের ওয়েবসাইটে তৈরি থাকা কার্ট চেকআউট করে অর্ডারের পেমেন্ট সম্পন্ন করেন।' }],
        },
        {
          segments: [
            { text: 'অ্যাপে ফিরে এসে ' },
            { text: 'সাপ্লায়ার', bold: true },
            { text: ' সারিতে নিচের তথ্যগুলো আপডেট করেন:' },
          ],
          children: [
            [
              { text: 'Ordered', bold: true },
              { text: ' পরিমাণ — প্রকৃতপক্ষে কয়টি পিস কেনা হয়েছে।' },
            ],
            [
              { text: 'Order # (Store Order ID)', bold: true },
              { text: ' — স্টোরের অর্ডার নম্বর (যেমন ' },
              { text: '#ZR-9001', code: true },
              { text: ')। ' },
              { text: 'এটি সবসময় সতর্কতার সাথে দিন', bold: true },
              { text: ', কারণ ধাপ ৪-এ এই Order #-এর ওপর ভিত্তি করেই Store AP Bill তৈরি হয়।' },
            ],
            [
              { text: 'Tracking URL / Tracking ID', bold: true },
              { text: ' — চেকআউটের সময় এটি ঐচ্ছিক; স্টোর বক্স শিপ করার সাথে সাথেই এটি যোগ করুন।' },
            ],
          ],
        },
      ],
    },
    subTenant: {
      heading: '৩.২ অ্যাপ টেন্যান্ট সাপ্লায়ারের পক্ষে Ordered মার্ক করেন',
      intro: [
        { text: 'কোনো সাপ্লায়ার ব্যস্ত থাকলে বা নিজে পোর্টাল আপডেট না করে WhatsApp-এ অর্ডারের স্ক্রিনশট পাঠালে, ' },
        { text: 'অ্যাপ টেন্যান্ট', bold: true },
        { text: ' স্টাফ তার হয়ে এটি রেকর্ড করে দিতে পারেন:' },
      ],
      steps: [
        {
          segments: [
            { text: 'Order lines', bold: true },
            { text: '-এ সরাসরি সারির সেলগুলোতে ' },
            { text: 'Ordered', bold: true },
            { text: ' পরিমাণ, ' },
            { text: 'Order # (Store Order ID)', bold: true },
            { text: ' এবং ' },
            { text: 'Tracking', bold: true },
            { text: ' লিখুন (অথবা ' },
            { text: 'Edit order line', bold: true },
            { text: ' খুলুন)।' },
          ],
        },
        {
          segments: [
            { text: 'সেভ করার আগে নিশ্চিত করুন আইটেমের স্ট্যাটাস ' },
            { text: 'Processing', bold: true },
            { text: ' আছে এবং ' },
            { text: 'Supplier', bold: true },
            { text: ' ও আসল দাম যা কেনা হয়েছে তার সাথে মিলছে।' },
          ],
        },
      ],
    },
    subSplit: {
      heading: '৩.৩ রিকোয়েস্টের শুধু একটি অংশ অর্ডার করা হলে কী হবে?',
      intro: [
        { text: 'কখনো কখনো কাস্টমার ' },
        { text: '৪ পিস', bold: true },
        { text: ' চান, কিন্তু স্টোরে মাত্র ' },
        { text: '২ পিস', bold: true },
        { text: ' স্টকে থাকে (অথবা আপনি একটি অর্ডারে ২টি এবং আরেকটি অর্ডারে ২টি কেনেন)।' },
      ],
      items: [
        [
          { text: 'শুধু ' },
          { text: 'Ordered', bold: true },
          { text: ' ঘরে ' },
          { text: '2', bold: true },
          { text: ' লিখুন।' },
        ],
        [
          { text: 'সিস্টেম স্বয়ংক্রিয়ভাবে ' },
          { text: '২টি', bold: true },
          { text: ' স্টোর থেকে আসার অপেক্ষায় দেখাবে এবং বাকি ' },
          { text: '২টি', bold: true },
          { text: ' ' },
          { text: 'Unplaced', bold: true },
          { text: ' হিসেবে রাখবে, যাতে আপনি বুঝতে পারেন আরও ২টি কেনা বা বাতিল করা বাকি আছে।' },
        ],
      ],
    },
  },
};

export interface ManualStoreApCopy {
  tocLabel: string;
  subtopics: ManualSubtopic[];
  chapterTitle: string;
  intro: RichTextSegment[];
  subWhat: {
    heading: string;
    items: RichTextSegment[][];
  };
  subStatus: {
    heading: string;
    intro: RichTextSegment[];
    items: RichTextSegment[][];
  };
  subHow: {
    heading: string;
    steps: ManualListItem[];
  };
  subUpdate: {
    heading: string;
    items: RichTextSegment[][];
  };
}

export const MANUAL_STORE_AP_COPY: Record<ManualLang, ManualStoreApCopy> = {
  en: {
    tocLabel: '4. Step 4: Creating Store AP Bills',
    subtopics: [
      { id: 'sub-ap-what', label: '4.1 What Is a Store AP Bill?' },
      { id: 'sub-ap-status', label: '4.2 Which Items Can Be Added?' },
      { id: 'sub-ap-how', label: '4.3 Order ID & Store Charges' },
      { id: 'sub-ap-update', label: '4.4 Updating Drafts & Refunds' },
    ],
    chapterTitle: '4. Step 4: Creating Store AP Bills',
    intro: [
      { text: 'Once the ' },
      { text: 'Supplier', bold: true },
      { text: ' places an order on a foreign website, the ' },
      { text: 'App Tenant', bold: true },
      { text: ' creates a ' },
      { text: 'Store AP Bill', bold: true },
      { text: ' so the system knows how much money we owe the Supplier for that order.' },
    ],
    subWhat: {
      heading: '4.1 What Is a Store AP Bill?',
      items: [
        [
          { text: 'The ' },
          { text: 'Supplier', bold: true },
          { text: ' pays the website (like Zara or H&M) using their own card abroad.' },
        ],
        [
          { text: 'A ' },
          { text: 'Store AP Bill', bold: true },
          { text: ' is the payout bill from the ' },
          { text: 'App Tenant', bold: true },
          { text: ' to the ' },
          { text: 'Supplier', bold: true },
          { text: ' to pay them back for what they actually spent.' },
        ],
        [
          { text: 'It is always kept in the ' },
          { text: "store's currency", bold: true },
          { text: ' (such as ' },
          { text: 'GBP', bold: true },
          { text: ', ' },
          { text: 'USD', bold: true },
          { text: ', or ' },
          { text: 'EUR', bold: true },
          { text: ')—not Taka.' },
        ],
      ],
    },
    subStatus: {
      heading: '4.2 Which Items Can Be Added? (Status & Rules)',
      intro: [{ text: 'An item will only show up as ready for a Store AP Bill when all of these are true:' }],
      items: [
        [
          { text: 'Status is Processing & Ordered > 0:', bold: true },
          { text: ' The item must already be marked ' },
          { text: 'Ordered', bold: true },
          { text: ' (items still in Draft, Requested, Unplaced, or Cancelled cannot be billed).' },
        ],
        [
          { text: 'Supplier is assigned:', bold: true },
          { text: ' The system needs to know which Supplier to pay back.' },
        ],
        [
          { text: 'Store Order # is filled in:', bold: true },
          { text: ' Items without an ' },
          { text: 'Order #', bold: true },
          { text: ' sit under ' },
          { text: 'No Order # / Unassigned items', italic: true },
          { text: ' until you enter their Store Order ID in Step 3.' },
        ],
        [
          { text: 'Unbilled pieces left:', bold: true },
          { text: ' It still has ordered pieces that are not already on another Store AP Bill.' },
        ],
      ],
    },
    subHow: {
      heading: '4.3 Order ID Grouping & Adding Shipping / Other Charges',
      steps: [
        {
          segments: [
            { text: 'Click ' },
            { text: 'Store AP bill', bold: true },
            { text: ' in the top header of Proxy Purchase.' },
          ],
        },
        {
          segments: [
            { text: 'How bills are grouped by Store Order ID:', bold: true },
            { text: ' On the left side, the app automatically groups all eligible items by ' },
            { text: 'Supplier + Store + Order #', bold: true },
            { text: '.' },
          ],
          children: [
            [
              { text: 'For example, ' },
              { text: 'Bob UK · zara.com · #ZR-9001', italic: true },
              { text: ' is one Store AP Bill, and ' },
              { text: 'Bob UK · zara.com · #ZR-9002', italic: true },
              { text: ' is a separate Store AP Bill.' },
            ],
            [
              { text: "If two different Customers' items were bought together in the same " },
              { text: '#ZR-9001', code: true },
              { text: ', they appear together inside that one Store AP Bill.' },
            ],
          ],
        },
        {
          segments: [
            { text: 'Click the ' },
            { text: 'Order #', bold: true },
            { text: ' group on the left to create or open its Store AP Bill.' },
          ],
        },
        {
          segments: [
            { text: 'How to add shipping, tax, and other charges:', bold: true },
            { text: ' Inside the bill screen (when creating a new bill or editing a ' },
            { text: 'Draft', bold: true },
            { text: " bill), fill in the three fee boxes in the store's currency:" },
          ],
          children: [
            [
              { text: 'Shipping fee', bold: true },
              { text: ' — delivery fee the website charged for that order.' },
            ],
            [
              { text: 'Tax fee', bold: true },
              { text: ' — any store VAT / sales tax not already included in the item price.' },
            ],
            [
              { text: 'Other fee', bold: true },
              { text: ' — any extra store charge (such as gift wrap or handling).' },
            ],
          ],
        },
        {
          segments: [
            { text: 'Save as a ' },
            { text: 'Draft', bold: true },
            { text: ' (if you still need to tweak fees) or ' },
            { text: 'Post', bold: true },
            { text: ' it.' },
          ],
        },
      ],
    },
    subUpdate: {
      heading: '4.4 Updating Drafts & Handling Refunds',
      items: [
        [
          { text: 'If the bill is still a Draft:', bold: true },
          { text: ' You can edit ' },
          { text: 'Shipping fee', bold: true },
          { text: ', ' },
          { text: 'Tax fee', bold: true },
          { text: ', and ' },
          { text: 'Other fee', bold: true },
          { text: ' anytime, or click ' },
          { text: 'Update Draft from Order', bold: true },
          { text: ' if more items were added to that same ' },
          { text: 'Order #', bold: true },
          { text: ' or a refund happened.' },
        ],
        [
          { text: 'If the bill is already Posted or Paid:', bold: true },
          { text: ' Fees and items are locked. If a store later refunds money for a damaged or missing item, the ' },
          { text: 'App Tenant', bold: true },
          { text: ' creates an ' },
          { text: 'AP Vendor Credit Note', bold: true },
          { text: ' from the resolved problem so the payout balance stays accurate.' },
        ],
      ],
    },
  },
  bn: {
    tocLabel: '৪. ধাপ ৪: স্টোর AP বিল তৈরি করা',
    subtopics: [
      { id: 'sub-ap-what', label: '৪.১ স্টোর AP বিল কী?' },
      { id: 'sub-ap-status', label: '৪.২ কোন আইটেমগুলো যোগ করা যাবে?' },
      { id: 'sub-ap-how', label: '৪.৩ Order ID ও স্টোরের চার্জসমূহ' },
      { id: 'sub-ap-update', label: '৪.৪ ড্রাফট আপডেট ও রিফান্ড' },
    ],
    chapterTitle: '৪. ধাপ ৪: স্টোর AP বিল তৈরি করা',
    intro: [
      { text: 'সাপ্লায়ার (Supplier)', bold: true },
      { text: ' বিদেশি ওয়েবসাইটে অর্ডার প্লেস করার পর ' },
      { text: 'অ্যাপ টেন্যান্ট (App Tenant)', bold: true },
      { text: ' একটি ' },
      { text: 'Store AP Bill', bold: true },
      { text: ' তৈরি করেন, যাতে সিস্টেম বুঝতে পারে ওই অর্ডারের জন্য সাপ্লায়ারকে কত টাকা পরিশোধ করতে হবে।' },
    ],
    subWhat: {
      heading: '৪.১ স্টোর AP বিল (Store AP Bill) কী?',
      items: [
        [
          { text: 'সাপ্লায়ার', bold: true },
          { text: ' বিদেশে তার নিজের কার্ড দিয়ে ওয়েবসাইটে (যেমন Zara বা H&M) পেমেন্ট করেন।' },
        ],
        [
          { text: 'Store AP Bill', bold: true },
          { text: ' হলো ' },
          { text: 'অ্যাপ টেন্যান্ট', bold: true },
          { text: ' থেকে ' },
          { text: 'সাপ্লায়ার', bold: true },
          { text: '-কে দেওয়া পরিশোধের বিল, যাতে তারা প্রকৃতপক্ষে যা খরচ করেছেন তা ফেরত পান।' },
        ],
        [
          { text: 'এটি সবসময় ' },
          { text: 'স্টোরের মুদ্রায়', bold: true },
          { text: ' (যেমন ' },
          { text: 'GBP', bold: true },
          { text: ', ' },
          { text: 'USD', bold: true },
          { text: ' বা ' },
          { text: 'EUR', bold: true },
          { text: ') রাখা হয় — টাকায় নয়।' },
        ],
      ],
    },
    subStatus: {
      heading: '৪.২ কোন আইটেমগুলো যোগ করা যাবে? (স্ট্যাটাস ও নিয়ম)',
      intro: [{ text: 'একটি আইটেম কেবল তখনই Store AP Bill-এর জন্য প্রস্তুত হিসেবে দেখা যাবে যখন নিচের সবগুলো শর্ত পূরণ হবে:' }],
      items: [
        [
          { text: 'স্ট্যাটাস Processing এবং Ordered > 0:', bold: true },
          { text: ' আইটেমটি অবশ্যই ইতিমধ্যে ' },
          { text: 'Ordered', bold: true },
          { text: ' হিসেবে মার্ক করা থাকতে হবে (Draft, Requested, Unplaced বা Cancelled অবস্থার আইটেম বিল করা যাবে না)।' },
        ],
        [
          { text: 'সাপ্লায়ার নির্ধারিত থাকতে হবে:', bold: true },
          { text: ' কোন সাপ্লায়ারকে টাকা ফেরত দিতে হবে তা সিস্টেমের জানা থাকতে হবে।' },
        ],
        [
          { text: 'Store Order # পূরণ করা থাকতে হবে:', bold: true },
          { text: ' ' },
          { text: 'Order #', bold: true },
          { text: ' ছাড়া আইটেমগুলো ধাপ ৩-এ Store Order ID না দেওয়া পর্যন্ত ' },
          { text: 'No Order # / Unassigned items', italic: true },
          { text: ' অংশে পড়ে থাকে।' },
        ],
        [
          { text: 'বিল না হওয়া পিস বাকি থাকতে হবে:', bold: true },
          { text: ' অর্ডার করা এমন পিস থাকতে হবে যা ইতিমধ্যে অন্য কোনো Store AP Bill-এ যোগ করা হয়নি।' },
        ],
      ],
    },
    subHow: {
      heading: '৪.৩ Order ID গ্রুপিং এবং শিপিং / অন্যান্য চার্জ যোগ করা',
      steps: [
        {
          segments: [
            { text: 'Proxy Purchase-এর উপরের হেডারে ' },
            { text: 'Store AP bill', bold: true },
            { text: ' বাটনে ক্লিক করুন।' },
          ],
        },
        {
          segments: [
            { text: 'Store Order ID অনুযায়ী বিল কীভাবে গ্রুপ হয়:', bold: true },
            { text: ' বাম পাশে অ্যাপ স্বয়ংক্রিয়ভাবে সব যোগ্য আইটেমকে ' },
            { text: 'Supplier + Store + Order #', bold: true },
            { text: ' অনুযায়ী গ্রুপ করে দেখায়।' },
          ],
          children: [
            [
              { text: 'উদাহরণস্বরূপ, ' },
              { text: 'Bob UK · zara.com · #ZR-9001', italic: true },
              { text: ' হলো একটি Store AP Bill, আর ' },
              { text: 'Bob UK · zara.com · #ZR-9002', italic: true },
              { text: ' হলো আরেকটি আলাদা Store AP Bill।' },
            ],
            [
              { text: 'যদি দুইজন ভিন্ন কাস্টমারের পণ্য একসাথে একই ' },
              { text: '#ZR-9001', code: true },
              { text: '-এ কেনা হয়ে থাকে, তবে সেগুলো ওই একটি Store AP Bill-এর ভেতরেই একসাথে দেখাবে।' },
            ],
          ],
        },
        {
          segments: [
            { text: 'নতুন Store AP Bill তৈরি করতে বা খুলতে বাম পাশের ' },
            { text: 'Order #', bold: true },
            { text: ' গ্রুপে ক্লিক করুন।' },
          ],
        },
        {
          segments: [
            { text: 'শিপিং, ট্যাক্স ও অন্যান্য চার্জ কীভাবে যোগ করবেন:', bold: true },
            { text: ' বিল স্ক্রিনের ভেতরে (নতুন বিল তৈরি করার সময় বা ' },
            { text: 'Draft', bold: true },
            { text: ' বিল এডিট করার সময়) স্টোরের মুদ্রায় নিচের তিনটি ফি বক্স পূরণ করুন:' },
          ],
          children: [
            [
              { text: 'Shipping fee', bold: true },
              { text: ' — ওই অর্ডারের জন্য ওয়েবসাইট যে ডেলিভারি চার্জ নিয়েছে।' },
            ],
            [
              { text: 'Tax fee', bold: true },
              { text: ' — পণ্যের দামের মধ্যে আগে থেকে অন্তর্ভুক্ত না থাকা কোনো স্টোর VAT / সেলস ট্যাক্স।' },
            ],
            [
              { text: 'Other fee', bold: true },
              { text: ' — স্টোরের অন্য কোনো অতিরিক্ত চার্জ (যেমন গিফট র‍্যাপ বা হ্যান্ডলিং)।' },
            ],
          ],
        },
        {
          segments: [
            { text: 'ফি পরে আরও পরিবর্তন করার প্রয়োজন হলে ' },
            { text: 'Draft', bold: true },
            { text: ' হিসেবে সেভ করুন, অথবা চূড়ান্ত করতে ' },
            { text: 'Post', bold: true },
            { text: ' করুন।' },
          ],
        },
      ],
    },
    subUpdate: {
      heading: '৪.৪ ড্রাফট আপডেট ও রিফান্ড পরিচালনা',
      items: [
        [
          { text: 'বিলটি যদি এখনো Draft অবস্থায় থাকে:', bold: true },
          { text: ' আপনি যেকোনো সময় ' },
          { text: 'Shipping fee', bold: true },
          { text: ', ' },
          { text: 'Tax fee', bold: true },
          { text: ' ও ' },
          { text: 'Other fee', bold: true },
          { text: ' এডিট করতে পারবেন, অথবা একই ' },
          { text: 'Order #', bold: true },
          { text: '-এ নতুন আইটেম যোগ হলে বা রিফান্ড হলে ' },
          { text: 'Update Draft from Order', bold: true },
          { text: ' ক্লিক করতে পারবেন।' },
        ],
        [
          { text: 'বিলটি যদি ইতিমধ্যে Posted বা Paid হয়ে থাকে:', bold: true },
          { text: ' ফি এবং আইটেমগুলো লক হয়ে যায়। পরবর্তীতে কোনো স্টোর যদি ক্ষতিগ্রস্ত বা মিসিং পণ্যের জন্য টাকা রিফান্ড করে, তবে ' },
          { text: 'অ্যাপ টেন্যান্ট', bold: true },
          { text: ' সমাধান হওয়া সমস্যা থেকে একটি ' },
          { text: 'AP Vendor Credit Note', bold: true },
          { text: ' তৈরি করেন যাতে পেআউট ব্যালেন্স সঠিক থাকে।' },
        ],
      ],
    },
  },
};

export interface ManualUkCopy {
  tocLabel: string;
  subtopics: ManualSubtopic[];
  chapterTitle: string;
  intro: RichTextSegment[];
  subParcels: {
    heading: string;
    steps: ManualListItem[];
  };
  subIssues: {
    heading: string;
    items: RichTextSegment[][];
  };
  subComm: {
    heading: string;
    items: RichTextSegment[][];
  };
  subResolve: {
    heading: string;
    steps: ManualListItem[];
  };
}

export const MANUAL_UK_COPY: Record<ManualLang, ManualUkCopy> = {
  en: {
    tocLabel: '5. Step 5: Receiving & Problems',
    subtopics: [
      { id: 'sub-uk-parcels', label: '5.1 Checking Incoming Boxes' },
      { id: 'sub-uk-issues', label: '5.2 Damaged, Wrong or Missing' },
      { id: 'sub-uk-comm', label: '5.3 Supplier ↔ Store Communication' },
      { id: 'sub-uk-resolve', label: '5.4 App Tenant Resolves Problems' },
    ],
    chapterTitle: '5. Step 5: Receiving Boxes & Store Problems',
    intro: [
      { text: 'When the store delivers boxes to the ' },
      { text: 'Supplier', bold: true },
      { text: ' abroad, the Supplier (or ' },
      { text: 'App Tenant', bold: true },
      { text: ' on their behalf) checks what arrived, flags any missing, damaged, or delayed items, and records any store communication.' },
    ],
    subParcels: {
      heading: '5.1 Checking Incoming Boxes (UK Parcels)',
      steps: [
        {
          segments: [
            { text: 'Open the ' },
            { text: 'UK Parcels', bold: true },
            { text: ' tab in the top bar (or use the ' },
            { text: 'Supplier Portal', bold: true },
            { text: ').' },
          ],
        },
        {
          segments: [{ text: 'Find the box using its tracking number.' }],
        },
        {
          segments: [
            { text: 'Check the items inside and mark each one as ' },
            { text: 'Good', bold: true },
            { text: ', ' },
            { text: 'Damaged', bold: true },
            { text: ', or ' },
            { text: 'Wrong Item', bold: true },
            { text: '.' },
          ],
        },
        {
          segments: [
            { text: 'Only ' },
            { text: 'Good', bold: true },
            { text: ' items become ' },
            { text: 'UK Ready', bold: true },
            { text: ' to fly to Bangladesh! If one order arrives in 2 or 3 separate boxes, just record each box as it arrives.' },
          ],
        },
      ],
    },
    subIssues: {
      heading: '5.2 Damaged, Wrong, Missing, or Delayed / Lost Boxes',
      items: [
        [
          { text: 'Damaged or Wrong Item:', bold: true },
          { text: ' When you save an item as ' },
          { text: 'Damaged', bold: true },
          { text: ' or ' },
          { text: 'Wrong Item', bold: true },
          { text: ' (with a quick comment), the system automatically opens a problem report (' },
          { text: 'UK Complaint', bold: true },
          { text: ') and stops that item from being put on a cargo flight.' },
        ],
        [
          { text: 'Missing Items from a Box:', bold: true },
          { text: ' If the box arrived but some pieces were missing, click ' },
          { text: 'Flag Missing Item', bold: true },
          { text: ' on that order.' },
        ],
        [
          { text: 'Delayed or Lost Box:', bold: true },
          { text: ' If the courier lost the whole box and it never arrived, click ' },
          { text: 'Mark Parcel Lost', bold: true },
          { text: ' on that unreceived parcel.' },
        ],
      ],
    },
    subComm: {
      heading: '5.3 Supplier ↔ Store Communication',
      items: [
        [
          { text: 'The ' },
          { text: 'Supplier', bold: true },
          { text: ' talks directly to the store (chasing delayed boxes, returning broken or wrong items, or asking for a replacement or refund).' },
        ],
        [
          { text: 'In the app, the ' },
          { text: 'Supplier', bold: true },
          { text: ' types the ' },
          { text: 'Return tracking #', bold: true },
          { text: ' and ' },
          { text: 'comments', bold: true },
          { text: ' on the problem so the ' },
          { text: 'App Tenant', bold: true },
          { text: ' can see the latest update from the store.' },
        ],
        [
          { text: 'Important rule:', bold: true },
          { text: ' Suppliers only report and update problems—they never close/resolve a complaint themselves. Only the ' },
          { text: 'App Tenant', bold: true },
          { text: ' resolves it.' },
        ],
      ],
    },
    subResolve: {
      heading: '5.4 App Tenant Resolves the Problem (UK Complaints)',
      steps: [
        {
          segments: [
            { text: 'Click ' },
            { text: 'UK Complaints', bold: true },
            { text: ' in the top header (or click a red ' },
            { text: '', badge: 'Open Complaint' },
            { text: ' badge on any row).' },
          ],
        },
        {
          segments: [{ text: 'Pick how the problem ended:' }],
          children: [
            [
              { text: 'Replaced', bold: true },
              { text: ' — The store sent a new item (when the replacement box arrives, mark it as ' },
              { text: 'Good', bold: true },
              { text: ' in UK Parcels).' },
            ],
            [
              { text: 'Refunded', bold: true },
              { text: ' — The store gave the money back (the app shows whether it updates a Draft Store AP Bill or needs an ' },
              { text: 'AP Vendor Credit Note', bold: true },
              { text: ').' },
            ],
            [
              { text: 'Written Off', bold: true },
              { text: ' — No replacement or refund; choose who takes the loss (Store, Supplier, or App Tenant).' },
            ],
          ],
        },
      ],
    },
  },
  bn: {
    tocLabel: '৫. ধাপ ৫: বক্স রিসিভ ও সমস্যা সমাধান',
    subtopics: [
      { id: 'sub-uk-parcels', label: '৫.১ আসা বক্স পরীক্ষা করা' },
      { id: 'sub-uk-issues', label: '৫.২ ক্ষতিগ্রস্ত, ভুল বা মিসিং পণ্য' },
      { id: 'sub-uk-comm', label: '৫.৩ সাপ্লায়ার ↔ স্টোর যোগাযোগ' },
      { id: 'sub-uk-resolve', label: '৫.৪ অ্যাপ টেন্যান্ট সমস্যা সমাধান করেন' },
    ],
    chapterTitle: '৫. ধাপ ৫: বক্স রিসিভ ও স্টোরের সমস্যা',
    intro: [
      { text: 'স্টোর বিদেশে থাকা ' },
      { text: 'সাপ্লায়ার (Supplier)', bold: true },
      { text: '-এর কাছে বক্স ডেলিভারি দেওয়ার পর, সাপ্লায়ার (অথবা তার পক্ষে ' },
      { text: 'অ্যাপ টেন্যান্ট', bold: true },
      { text: ') কী কী এসেছে তা পরীক্ষা করেন, কোনো মিসিং, ক্ষতিগ্রস্ত বা দেরি হওয়া পণ্য থাকলে তা চিহ্নিত করেন এবং স্টোরের সাথে যোগাযোগের তথ্য রেকর্ড করেন।' },
    ],
    subParcels: {
      heading: '৫.১ আসা বক্স পরীক্ষা করা (UK Parcels)',
      steps: [
        {
          segments: [
            { text: 'উপরের বারে ' },
            { text: 'UK Parcels', bold: true },
            { text: ' ট্যাব খুলুন (অথবা ' },
            { text: 'Supplier Portal', bold: true },
            { text: ' ব্যবহার করুন)।' },
          ],
        },
        {
          segments: [{ text: 'ট্র্যাকিং নম্বর দিয়ে বক্সটি খুঁজে বের করুন।' }],
        },
        {
          segments: [
            { text: 'ভেতরের পণ্যগুলো পরীক্ষা করে প্রতিটিকে ' },
            { text: 'Good', bold: true },
            { text: ', ' },
            { text: 'Damaged', bold: true },
            { text: ' অথবা ' },
            { text: 'Wrong Item', bold: true },
            { text: ' হিসেবে মার্ক করুন।' },
          ],
        },
        {
          segments: [
            { text: 'শুধুমাত্র ' },
            { text: 'Good', bold: true },
            { text: ' পণ্যগুলোই বাংলাদেশে ফ্লাই করার জন্য ' },
            { text: 'UK Ready', bold: true },
            { text: ' হয়! একটি অর্ডার ২ বা ৩টি আলাদা বক্সে এলে প্রতিটি বক্স পৌঁছানোর সাথে সাথে সেগুলো রেকর্ড করুন।' },
          ],
        },
      ],
    },
    subIssues: {
      heading: '৫.২ ক্ষতিগ্রস্ত, ভুল, মিসিং বা দেরি হওয়া / হারানো বক্স',
      items: [
        [
          { text: 'Damaged বা Wrong Item:', bold: true },
          { text: ' আপনি কোনো পণ্যকে (একটি সংক্ষিপ্ত মন্তব্যসহ) ' },
          { text: 'Damaged', bold: true },
          { text: ' বা ' },
          { text: 'Wrong Item', bold: true },
          { text: ' হিসেবে সেভ করলে সিস্টেম স্বয়ংক্রিয়ভাবে একটি সমস্যা রিপোর্ট (' },
          { text: 'UK Complaint', bold: true },
          { text: ') খোলে এবং ওই পণ্যটিকে কার্গো ফ্লাইটে তোলা থেকে বিরত রাখে।' },
        ],
        [
          { text: 'বক্সে পণ্য মিসিং থাকলে:', bold: true },
          { text: ' বক্স এসেছে কিন্তু কিছু পিস কম থাকলে ওই অর্ডারে ' },
          { text: 'Flag Missing Item', bold: true },
          { text: ' ক্লিক করুন।' },
        ],
        [
          { text: 'দেরি হওয়া বা হারানো বক্স:', bold: true },
          { text: ' কুরিয়ার পুরো বক্সটি হারিয়ে ফেললে এবং তা কখনোই না পৌঁছালে, না-পাওয়া পার্সেলটিতে ' },
          { text: 'Mark Parcel Lost', bold: true },
          { text: ' ক্লিক করুন।' },
        ],
      ],
    },
    subComm: {
      heading: '৫.৩ সাপ্লায়ার ↔ স্টোর যোগাযোগ',
      items: [
        [
          { text: 'সাপ্লায়ার', bold: true },
          { text: ' সরাসরি স্টোরের সাথে কথা বলেন (দেরি হওয়া বক্সের খোঁজ নেওয়া, ভাঙা বা ভুল পণ্য ফেরত পাঠানো, অথবা রিপ্লেসমেন্ট বা রিফান্ড চাওয়া)।' },
        ],
        [
          { text: 'অ্যাপে ' },
          { text: 'সাপ্লায়ার', bold: true },
          { text: ' সমস্যাটির ওপর ' },
          { text: 'Return tracking #', bold: true },
          { text: ' এবং ' },
          { text: 'comments', bold: true },
          { text: ' লিখে দেন, যাতে ' },
          { text: 'অ্যাপ টেন্যান্ট', bold: true },
          { text: ' স্টোরের সর্বশেষ আপডেট দেখতে পান।' },
        ],
        [
          { text: 'গুরুত্বপূর্ণ নিয়ম:', bold: true },
          { text: ' সাপ্লায়াররা কেবল সমস্যা রিপোর্ট ও আপডেট করেন — তারা কখনো নিজেরা অভিযোগ (complaint) বন্ধ বা সমাধান করেন না। কেবল ' },
          { text: 'অ্যাপ টেন্যান্ট', bold: true },
          { text: ' এটি সমাধান করেন।' },
        ],
      ],
    },
    subResolve: {
      heading: '৫.৪ অ্যাপ টেন্যান্ট সমস্যার সমাধান করেন (UK Complaints)',
      steps: [
        {
          segments: [
            { text: 'উপরের হেডারে ' },
            { text: 'UK Complaints', bold: true },
            { text: ' ক্লিক করুন (অথবা যেকোনো সারিতে থাকা লাল ' },
            { text: '', badge: 'Open Complaint' },
            { text: ' ব্যাজে ক্লিক করুন)।' },
          ],
        },
        {
          segments: [{ text: 'সমস্যাটির সমাধান কীভাবে হলো তা নির্বাচন করুন:' }],
          children: [
            [
              { text: 'Replaced', bold: true },
              { text: ' — স্টোর নতুন পণ্য পাঠিয়েছে (রিপ্লেসমেন্ট বক্স এলে UK Parcels-এ গিয়ে সেটিকে ' },
              { text: 'Good', bold: true },
              { text: ' হিসেবে মার্ক করুন)।' },
            ],
            [
              { text: 'Refunded', bold: true },
              { text: ' — স্টোর টাকা ফেরত দিয়েছে (এটি Draft Store AP Bill আপডেট করবে নাকি একটি ' },
              { text: 'AP Vendor Credit Note', bold: true },
              { text: ' লাগবে, তা অ্যাপ দেখিয়ে দেবে)।' },
            ],
            [
              { text: 'Written Off', bold: true },
              { text: ' — কোনো রিপ্লেসমেন্ট বা রিফান্ড পাওয়া যায়নি; ক্ষতিটি কে বহন করবে তা নির্বাচন করুন (Store, Supplier নাকি App Tenant)।' },
            ],
          ],
        },
      ],
    },
  },
};

export interface ManualCargoCopy {
  tocLabel: string;
  subtopics: ManualSubtopic[];
  chapterTitle: string;
  intro: RichTextSegment[];
  subReady: {
    heading: string;
    items: RichTextSegment[][];
  };
  subCreate: {
    heading: string;
    steps: ManualListItem[];
  };
  subTrack: {
    heading: string;
    intro: RichTextSegment[];
    items: RichTextSegment[][];
  };
  subBill: {
    heading: string;
    steps: ManualListItem[];
  };
}

export const MANUAL_CARGO_COPY: Record<ManualLang, ManualCargoCopy> = {
  en: {
    tocLabel: '6. Step 6: Cargo Flights & Bills',
    subtopics: [
      { id: 'sub-flight-ready', label: '6.1 Which Items Can Fly?' },
      { id: 'sub-flight-create', label: '6.2 Create Shipment & Add Items' },
      { id: 'sub-flight-track', label: '6.3 Airport & BD Arrival' },
      { id: 'sub-flight-bill', label: '6.4 Weight, Cargo AP Bill & Claims' },
    ],
    chapterTitle: '6. Step 6: Cargo Flights, Shipments & Cargo Bills',
    intro: [
      { text: 'Once items are received in ' },
      { text: 'Good', bold: true },
      { text: ' condition abroad, it is time to put them on an air cargo flight to Bangladesh. In the app, a flight is called a ' },
      { text: 'Shipment', bold: true },
      { text: ', and the ' },
      { text: 'App Tenant', bold: true },
      { text: ' creates the shipment, tracks the flight, and records the ' },
      { text: 'Cargo AP Bill', bold: true },
      { text: '.' },
    ],
    subReady: {
      heading: '6.1 Which Items Are Ready to Fly?',
      items: [
        [
          { text: 'Only items marked ' },
          { text: 'Good', bold: true },
          { text: ' in ' },
          { text: 'UK Parcels', bold: true },
          { text: ' (Step 5) have ' },
          { text: 'UK Ready', bold: true },
          { text: ' pieces available to add to a flight.' },
        ],
        [
          { text: 'Items that are still ' },
          { text: 'UK Pending', bold: true },
          { text: ' (not arrived yet), ' },
          { text: 'Damaged', bold: true },
          { text: ', ' },
          { text: 'Wrong Item', bold: true },
          { text: ', ' },
          { text: 'Missing', bold: true },
          { text: ', or have an ' },
          { text: 'Open Complaint', bold: true },
          { text: ' cannot be added to a shipment.' },
        ],
      ],
    },
    subCreate: {
      heading: '6.2 Create a Shipment & Add Items',
      steps: [
        {
          segments: [
            { text: 'Click ' },
            { text: 'Cargo AP bill', bold: true },
            { text: ' in the top header of Proxy Purchase to open Shipments.' },
          ],
        },
        {
          segments: [
            { text: 'Click ' },
            { text: 'Create shipment', bold: true },
            { text: ' to start a new flight (it starts as a ' },
            { text: 'Draft', bold: true },
            { text: ').' },
          ],
        },
        {
          segments: [
            { text: 'Click ' },
            { text: 'Add item', bold: true },
            { text: ' to pick ' },
            { text: 'UK Ready', bold: true },
            { text: ' items and choose how many pieces are going on this flight. ' },
            {
              text: '(Multiple Suppliers can share one flight, or one order can be split across different flights.)',
              italic: true,
            },
          ],
        },
        {
          segments: [
            { text: 'Important rule:', bold: true },
            { text: ' Once the flight moves out of ' },
            { text: 'Draft', bold: true },
            { text: ', the item list is locked so nobody accidentally changes what is inside the boxes. If you need to cancel a flight before Cargo checks it in, click ' },
            { text: 'Cancel Flight', bold: true },
            { text: ' to send all items back to ' },
            { text: 'UK Ready', bold: true },
            { text: '.' },
          ],
        },
      ],
    },
    subTrack: {
      heading: '6.3 Airport Check-In & Arriving in Bangladesh',
      intro: [
        { text: 'Remember: ' },
        { text: 'Cargo', bold: true },
        { text: ' never logs into this app—the ' },
        { text: 'App Tenant', bold: true },
        { text: ' enters all flight updates:' },
      ],
      items: [
        [
          { text: 'At Airport Check-In (Cargo Warehouse):', bold: true },
          { text: ' Enter how many pieces ' },
          { text: 'Cargo', bold: true },
          { text: ' received. If anything was short at handoff, split the difference into ' },
          { text: 'Return UK', bold: true },
          { text: ' (goes back to UK Ready) or ' },
          { text: 'Handoff Lost', bold: true },
          { text: ' (with a Cargo Claim amount).' },
        ],
        [
          { text: 'In Flight → Arrived in BD:', bold: true },
          { text: ' When the plane lands in Bangladesh, count what arrived: good pieces go into ' },
          { text: 'BD Warehouse', bold: true },
          { text: ' (ready for packing!), while any ' },
          { text: 'BD Damaged', bold: true },
          { text: ' or ' },
          { text: 'Flight Lost', bold: true },
          { text: ' items are recorded with a Cargo Claim amount and automatically excluded from Customer bills.' },
        ],
      ],
    },
    subBill: {
      heading: '6.4 Total Weight, Cargo AP Bill & Cargo Claims',
      steps: [
        {
          segments: [
            { text: "Enter the flight's " },
            { text: 'Total weight', bold: true },
            { text: ' and click ' },
            { text: 'Save weight', bold: true },
            { text: '.' },
          ],
        },
        {
          segments: [
            { text: 'Click ' },
            { text: 'Add cargo AP bill', bold: true },
            { text: ' to create the ' },
            { text: 'Cargo AP Bill', bold: true },
            { text: ' (the bill we owe the ' },
            { text: 'Cargo', bold: true },
            { text: ' company for flying this shipment) in the currency they charge.' },
          ],
        },
        {
          segments: [
            { text: 'Cargo Claims:', bold: true },
            { text: ' If Cargo lost or damaged anything during handoff or flight, the claim amount automatically deducts from the Cargo AP Bill (and any extra credit carries forward to reduce future Cargo AP Bills).' },
          ],
        },
      ],
    },
  },
  bn: {
    tocLabel: '৬. ধাপ ৬: কার্গো ফ্লাইট ও বিল',
    subtopics: [
      { id: 'sub-flight-ready', label: '৬.১ কোন পণ্যগুলো ফ্লাই করতে পারবে?' },
      { id: 'sub-flight-create', label: '৬.২ শিপমেন্ট তৈরি ও পণ্য যোগ' },
      { id: 'sub-flight-track', label: '৬.৩ এয়ারপোর্ট ও বাংলাদেশে পৌঁছানো' },
      { id: 'sub-flight-bill', label: '৬.৪ ওজন, কার্গো AP বিল ও ক্লেইম' },
    ],
    chapterTitle: '৬. ধাপ ৬: কার্গো ফ্লাইট, শিপমেন্ট ও কার্গো বিল',
    intro: [
      { text: 'বিদেশে পণ্যগুলো ' },
      { text: 'Good', bold: true },
      { text: ' অবস্থায় রিসিভ হওয়ার পর, সেগুলো এয়ার কার্গো ফ্লাইটে করে বাংলাদেশে পাঠানোর সময় হয়। অ্যাপে একটি ফ্লাইটকে ' },
      { text: 'Shipment', bold: true },
      { text: ' বলা হয়, এবং ' },
      { text: 'অ্যাপ টেন্যান্ট (App Tenant)', bold: true },
      { text: ' শিপমেন্ট তৈরি করেন, ফ্লাইট ট্র্যাক করেন এবং ' },
      { text: 'Cargo AP Bill', bold: true },
      { text: ' রেকর্ড করেন।' },
    ],
    subReady: {
      heading: '৬.১ কোন পণ্যগুলো ফ্লাই করার জন্য প্রস্তুত?',
      items: [
        [
          { text: 'শুধুমাত্র ' },
          { text: 'UK Parcels', bold: true },
          { text: ' (ধাপ ৫)-এ ' },
          { text: 'Good', bold: true },
          { text: ' হিসেবে মার্ক করা পণ্যগুলোরই ' },
          { text: 'UK Ready', bold: true },
          { text: ' পিস ফ্লাইটে যোগ করার জন্য পাওয়া যায়।' },
        ],
        [
          { text: 'যেসব পণ্য এখনো ' },
          { text: 'UK Pending', bold: true },
          { text: ' (এখনো পৌঁছায়নি), ' },
          { text: 'Damaged', bold: true },
          { text: ', ' },
          { text: 'Wrong Item', bold: true },
          { text: ', ' },
          { text: 'Missing', bold: true },
          { text: ' বা যেগুলোতে ' },
          { text: 'Open Complaint', bold: true },
          { text: ' আছে, সেগুলো শিপমেন্টে যোগ করা যাবে না।' },
        ],
      ],
    },
    subCreate: {
      heading: '৬.২ শিপমেন্ট তৈরি করা ও পণ্য যোগ করা',
      steps: [
        {
          segments: [
            { text: 'Shipments খুলতে Proxy Purchase-এর উপরের হেডারে ' },
            { text: 'Cargo AP bill', bold: true },
            { text: ' ক্লিক করুন।' },
          ],
        },
        {
          segments: [
            { text: 'নতুন ফ্লাইট শুরু করতে ' },
            { text: 'Create shipment', bold: true },
            { text: ' ক্লিক করুন (এটি ' },
            { text: 'Draft', bold: true },
            { text: ' অবস্থায় শুরু হয়)।' },
          ],
        },
        {
          segments: [
            { text: 'UK Ready', bold: true },
            { text: ' পণ্য বাছাই করতে এবং এই ফ্লাইটে কয়টি পিস যাচ্ছে তা নির্বাচন করতে ' },
            { text: 'Add item', bold: true },
            { text: ' ক্লিক করুন। ' },
            {
              text: '(একাধিক সাপ্লায়ার একটি ফ্লাইট শেয়ার করতে পারেন, অথবা একটি অর্ডার বিভিন্ন ফ্লাইটে ভাগ করে পাঠানো যায়।)',
              italic: true,
            },
          ],
        },
        {
          segments: [
            { text: 'গুরুত্বপূর্ণ নিয়ম:', bold: true },
            { text: ' ফ্লাইট একবার ' },
            { text: 'Draft', bold: true },
            { text: ' থেকে এগিয়ে গেলে পণ্যের তালিকা লক হয়ে যায়, যাতে কেউ ভুলবশত বক্সের ভেতরের পণ্য পরিবর্তন না করে। কার্গো চেক-ইন করার আগে ফ্লাইট বাতিল করতে হলে ' },
            { text: 'Cancel Flight', bold: true },
            { text: ' ক্লিক করে সব পণ্য আবার ' },
            { text: 'UK Ready', bold: true },
            { text: '-তে ফেরত পাঠাতে পারেন।' },
          ],
        },
      ],
    },
    subTrack: {
      heading: '৬.৩ এয়ারপোর্ট চেক-ইন ও বাংলাদেশে পৌঁছানো',
      intro: [
        { text: 'মনে রাখবেন: ' },
        { text: 'কার্গো (Cargo)', bold: true },
        { text: ' কখনোই এই অ্যাপে লগইন করে না — ' },
        { text: 'অ্যাপ টেন্যান্ট', bold: true },
        { text: ' ফ্লাইটের সব আপডেট এন্ট্রি করেন:' },
      ],
      items: [
        [
          { text: 'এয়ারপোর্ট চেক-ইনে (Cargo Warehouse):', bold: true },
          { text: ' ' },
          { text: 'Cargo', bold: true },
          { text: ' কয়টি পিস রিসিভ করেছে তা লিখুন। হ্যান্ডঅফের সময় কোনো পিস কম থাকলে পার্থক্যটি ' },
          { text: 'Return UK', bold: true },
          { text: ' (যা আবার UK Ready-তে ফিরে যায়) অথবা ' },
          { text: 'Handoff Lost', bold: true },
          { text: ' (একটি Cargo Claim পরিমাণসহ)-এ ভাগ করে দিন।' },
        ],
        [
          { text: 'In Flight → Arrived in BD:', bold: true },
          { text: ' বিমান বাংলাদেশে অবতরণ করার পর কী কী পৌঁছেছে তা গণনা করুন: ভালো পিসগুলো ' },
          { text: 'BD Warehouse', bold: true },
          { text: '-এ যায় (প্যাক করার জন্য প্রস্তুত!), আর কোনো ' },
          { text: 'BD Damaged', bold: true },
          { text: ' বা ' },
          { text: 'Flight Lost', bold: true },
          { text: ' পণ্য থাকলে সেগুলো Cargo Claim পরিমাণসহ রেকর্ড করা হয় এবং স্বয়ংক্রিয়ভাবে কাস্টমারের বিল থেকে বাদ পড়ে যায়।' },
        ],
      ],
    },
    subBill: {
      heading: '৬.৪ মোট ওজন, কার্গো AP বিল ও কার্গো ক্লেইম',
      steps: [
        {
          segments: [
            { text: 'ফ্লাইটের ' },
            { text: 'Total weight', bold: true },
            { text: ' লিখুন এবং ' },
            { text: 'Save weight', bold: true },
            { text: ' ক্লিক করুন।' },
          ],
        },
        {
          segments: [
            { text: 'কার্গো (Cargo)', bold: true },
            { text: ' কোম্পানি যে মুদ্রায় চার্জ করে সেই মুদ্রায় ' },
            { text: 'Cargo AP Bill', bold: true },
            { text: ' (এই শিপমেন্ট উড়িয়ে আনার জন্য কার্গো কোম্পানিকে আমাদের প্রদেয় বিল) তৈরি করতে ' },
            { text: 'Add cargo AP bill', bold: true },
            { text: ' ক্লিক করুন।' },
          ],
        },
        {
          segments: [
            { text: 'কার্গো ক্লেইম (Cargo Claims):', bold: true },
            { text: ' হ্যান্ডঅফ বা ফ্লাইটের সময় কার্গো কোনো কিছু হারালে বা ক্ষতি করলে, ক্লেইমের পরিমাণ স্বয়ংক্রিয়ভাবে Cargo AP Bill থেকে কেটে নেওয়া হয় (এবং কোনো অতিরিক্ত ক্রেডিট থাকলে তা পরবর্তী Cargo AP Bill কমাতে সামনে যোগ হয়)।' },
          ],
        },
      ],
    },
  },
};

export interface ManualBdBundleCopy {
  tocLabel: string;
  subtopics: ManualSubtopic[];
  chapterTitle: string;
  intro: RichTextSegment[];
  subPack: {
    heading: string;
    steps: ManualListItem[];
  };
  subWeigh: {
    heading: string;
    steps: ManualListItem[];
  };
}

export const MANUAL_BD_BUNDLE_COPY: Record<ManualLang, ManualBdBundleCopy> = {
  en: {
    tocLabel: '7. Step 7: Local Warehouse & Bundles',
    subtopics: [
      { id: 'sub-bd-pack', label: '7.1 Pack Customer Bundle' },
      { id: 'sub-bd-weigh', label: '7.2 Weigh the Bundle' },
    ],
    chapterTitle: '7. Step 7: Local Warehouse & Customer Bundles',
    intro: [
      { text: 'Once the cargo flight lands in Bangladesh and the ' },
      { text: 'App Tenant', bold: true },
      { text: ' checks in the good items, they sit in the ' },
      { text: 'BD Warehouse', bold: true },
      { text: '. Now the Dhaka team gathers all arrived items for each Customer, packs them into one box (a ' },
      { text: 'Customer Bundle', bold: true },
      { text: '), and weighs it.' },
    ],
    subPack: {
      heading: '7.1 Create a Customer Bundle & Pack Arrived Items',
      steps: [
        {
          segments: [
            { text: 'Click ' },
            { text: 'AR bills', bold: true },
            { text: ' in the top header of Proxy Purchase and select the ' },
            { text: 'Customer', bold: true },
            { text: '.' },
          ],
        },
        {
          segments: [
            { text: 'Create a new ' },
            { text: 'Customer Bundle', bold: true },
            { text: ' (for example, ' },
            { text: 'BND-001', code: true },
            { text: ').' },
          ],
        },
        {
          segments: [
            { text: "Select the Customer's arrived " },
            { text: 'BD Warehouse', bold: true },
            { text: ' items and pack them into the bundle.' },
          ],
        },
        {
          segments: [
            { text: 'Note on lost items in BD:', bold: true },
            { text: ' If an unpacked item is lost inside the BD warehouse, it can be marked as local warehouse loss. Once an item is packed into a bundle or billed, it is protected from being marked lost.' },
          ],
        },
      ],
    },
    subWeigh: {
      heading: '7.2 Weigh the Packed Bundle',
      steps: [
        {
          segments: [{ text: "Put the Customer's packed package on the scale in Dhaka." }],
        },
        {
          segments: [
            { text: 'Enter the ' },
            { text: 'Bundle weight (kg)', bold: true },
            { text: ' on the bundle and save it.' },
          ],
        },
        {
          segments: [
            { text: 'Why this matters:', bold: true },
            { text: ' The final ' },
            { text: 'AR Cargo Bill', bold: true },
            { text: " (Step 8) uses this exact measured weight to calculate the Customer's Taka cargo charge!" },
          ],
        },
      ],
    },
  },
  bn: {
    tocLabel: '৭. ধাপ ৭: লোকাল ওয়্যারহাউস ও বান্ডেল',
    subtopics: [
      { id: 'sub-bd-pack', label: '৭.১ কাস্টমার বান্ডেল প্যাক করা' },
      { id: 'sub-bd-weigh', label: '৭.২ বান্ডেল ওজন করা' },
    ],
    chapterTitle: '৭. ধাপ ৭: লোকাল ওয়্যারহাউস ও কাস্টমার বান্ডেল',
    intro: [
      { text: 'কার্গো ফ্লাইট বাংলাদেশে অবতরণ করার পর এবং ' },
      { text: 'অ্যাপ টেন্যান্ট (App Tenant)', bold: true },
      { text: ' ভালো পণ্যগুলো চেক-ইন করার পর সেগুলো ' },
      { text: 'BD Warehouse', bold: true },
      { text: '-এ থাকে। এখন ঢাকা টিম প্রতিটি কাস্টমারের জন্য আসা সব পণ্য একত্রিত করে একটি বক্সে প্যাক করেন (যাকে ' },
      { text: 'Customer Bundle', bold: true },
      { text: ' বলা হয়) এবং সেটির ওজন মাপেন।' },
    ],
    subPack: {
      heading: '৭.১ কাস্টমার বান্ডেল তৈরি ও আসা পণ্য প্যাক করা',
      steps: [
        {
          segments: [
            { text: 'Proxy Purchase-এর উপরের হেডারে ' },
            { text: 'AR bills', bold: true },
            { text: ' ক্লিক করুন এবং ' },
            { text: 'Customer', bold: true },
            { text: ' নির্বাচন করুন।' },
          ],
        },
        {
          segments: [
            { text: 'একটি নতুন ' },
            { text: 'Customer Bundle', bold: true },
            { text: ' তৈরি করুন (যেমন ' },
            { text: 'BND-001', code: true },
            { text: ')।' },
          ],
        },
        {
          segments: [
            { text: 'কাস্টমারের আসা ' },
            { text: 'BD Warehouse', bold: true },
            { text: ' পণ্যগুলো নির্বাচন করে বান্ডেলের ভেতর প্যাক করুন।' },
          ],
        },
        {
          segments: [
            { text: 'বাংলাদেশে হারানো পণ্য সম্পর্কে নোট:', bold: true },
            { text: ' আনপ্যাক থাকা কোনো পণ্য BD ওয়্যারহাউসের ভেতরে হারিয়ে গেলে সেটিকে লোকাল ওয়্যারহাউস লস হিসেবে মার্ক করা যায়। একবার কোনো পণ্য বান্ডেলে প্যাক হয়ে গেলে বা বিল হয়ে গেলে সেটি আর লস হিসেবে মার্ক করা যায় না।' },
          ],
        },
      ],
    },
    subWeigh: {
      heading: '৭.২ প্যাক করা বান্ডেল ওজন করা',
      steps: [
        {
          segments: [{ text: 'ঢাকায় স্কেলে কাস্টমারের প্যাক করা প্যাকেজটি রাখুন।' }],
        },
        {
          segments: [
            { text: 'বান্ডেলে ' },
            { text: 'Bundle weight (kg)', bold: true },
            { text: ' লিখুন এবং সেভ করুন।' },
          ],
        },
        {
          segments: [
            { text: 'এটি কেন জরুরি:', bold: true },
            { text: ' চূড়ান্ত ' },
            { text: 'AR Cargo Bill', bold: true },
            { text: ' (ধাপ ৮)-এ কাস্টমারের টাকার কার্গো চার্জ হিসাব করতে ঠিক এই মাপা ওজনটিই ব্যবহার করা হয়!' },
          ],
        },
      ],
    },
  },
};

export interface ManualBillingCopy {
  tocLabel: string;
  subtopics: ManualSubtopic[];
  chapterTitle: string;
  intro: RichTextSegment[];
  subStore: {
    heading: string;
    items: RichTextSegment[][];
  };
  subExtras: {
    heading: string;
    intro: RichTextSegment[];
    items: RichTextSegment[][];
  };
  subCargo: {
    heading: string;
    steps: ManualListItem[];
  };
  subHandover: {
    heading: string;
    steps: ManualListItem[];
  };
}

export const MANUAL_BILLING_COPY: Record<ManualLang, ManualBillingCopy> = {
  en: {
    tocLabel: '8. Step 8: AR Bills & Delivery',
    subtopics: [
      { id: 'sub-ar-store', label: '8.1 Store AR Bills (Taka)' },
      { id: 'sub-ar-extras', label: '8.2 Split Shipments & Fees' },
      { id: 'sub-ar-cargo', label: '8.3 AR Cargo Bill (Weight)' },
      { id: 'sub-ar-handover', label: '8.4 Payment & Handover' },
    ],
    chapterTitle: '8. Step 8: Customer AR Bills, Payment & Delivery',
    intro: [
      { text: 'Now it is time to bill the ' },
      { text: 'Customer', bold: true },
      { text: ' in ' },
      { text: 'Taka (BDT)', bold: true },
      { text: ', collect payment, and hand over their package. Every Customer Bundle staples two kinds of bills together: ' },
      { text: 'Store AR Bills', bold: true },
      { text: ' (for the items) and the ' },
      { text: 'AR Cargo Bill', bold: true },
      { text: ' (for the weight).' },
    ],
    subStore: {
      heading: '8.1 Store AR Bills (Item Cost in Taka)',
      items: [
        [
          { text: 'Grouped by Store Order #:', bold: true },
          { text: ' Store AR Bills are created per ' },
          { text: 'Customer + Store + Order #', bold: true },
          { text: ' (so items from Zara and H&M, or two different Store Order IDs, get their own clear bills).' },
        ],
        [
          { text: 'Draft & Print Copy:', bold: true },
          { text: ' You can create a ' },
          { text: 'Draft', bold: true },
          { text: ' AR bill and click ' },
          { text: 'Print', bold: true },
          { text: ' anytime to share or download a copy showing what was ordered and its Taka price.' },
        ],
        [
          { text: 'Finalizing after Arrival:', bold: true },
          { text: ' Only items that actually arrived and were packed into the bundle are finalized and issued for payment (lost or damaged items are automatically excluded).' },
        ],
        [
          { text: 'How the Taka price is calculated:', bold: true },
          { text: ' Real store checkout price + profit % + store extras (shipping/tax, added once per Order #) × the chosen exchange rate.' },
        ],
      ],
    },
    subExtras: {
      heading: '8.2 Same Order # in Different Shipments (Charges Only Once!)',
      intro: [
        { text: 'Sometimes items from the ' },
        { text: 'same Store Order #', bold: true },
        { text: ' (for example, ' },
        { text: '#ZR-9001', code: true },
        { text: ') arrive in Bangladesh on ' },
        { text: 'two different cargo flights', bold: true },
        { text: ' (Flight 1 and Flight 2). Here is how the system makes sure the Customer is never charged twice:' },
      ],
      items: [
        [
          { text: '1st Shipment (First Store AR Bill):', bold: true },
          { text: ' When the first item arrives and you create the ' },
          { text: '1st Store AR Bill', bold: true },
          { text: ' for ' },
          { text: '#ZR-9001', code: true },
          { text: ", the store's " },
          { text: 'shipping, tax, and other charges', bold: true },
          { text: ' are automatically pre-filled and added once.' },
        ],
        [
          { text: '2nd Shipment (Second Store AR Bill):', bold: true },
          { text: ' When the remaining item from ' },
          { text: '#ZR-9001', code: true },
          { text: ' arrives later on Flight 2 and you create the ' },
          { text: '2nd Store AR Bill', bold: true },
          { text: ', the system sees a Store AR Bill already exists for that Order #—so store shipping, tax, and other charges automatically stay ' },
          { text: '0', bold: true },
          { text: '!' },
        ],
        [
          { text: 'Separate Bundle Weights:', bold: true },
          { text: ' Each shipment/bundle is weighed separately in Dhaka, so each bundle gets its own ' },
          { text: 'AR Cargo Bill', bold: true },
          { text: ' for its own weight.' },
        ],
      ],
    },
    subCargo: {
      heading: '8.3 AR Cargo Bill (Weight Charge in Taka)',
      steps: [
        {
          segments: [
            { text: 'After weighing the bundle in Step 7, click ' },
            { text: 'Create AR Cargo Bill', bold: true },
            { text: ' on the bundle.' },
          ],
        },
        {
          segments: [
            { text: 'The system calculates the cargo charge in ' },
            { text: 'Taka (BDT)', bold: true },
            { text: ': ' },
            { text: 'Bundle Weight (kg) × Rate per kg × Exchange Rate', code: true },
            { text: '.' },
          ],
        },
        {
          segments: [
            { text: 'The ' },
            { text: 'AR Cargo Bill', bold: true },
            { text: " is automatically stapled together with the Customer's " },
            { text: 'Store AR Bills', bold: true },
            { text: ' inside the bundle so the Customer sees one clear total.' },
          ],
        },
      ],
    },
    subHandover: {
      heading: '8.4 Payment & Final Handover to Customer',
      steps: [
        {
          segments: [
            { text: "Record the Customer's " },
            { text: 'Taka (BDT)', bold: true },
            { text: ' payments on the AR bills inside the bundle (full or partial payments).' },
          ],
        },
        {
          segments: [
            { text: 'Hand over the packed box to the Customer and record the ' },
            { text: 'Handover / Delivered', bold: true },
            { text: ' quantity on the bundle.' },
          ],
        },
        {
          segments: [{ text: 'Once all items in a store order are billed/delivered (or resolved), the order is complete!' }],
        },
      ],
    },
  },
  bn: {
    tocLabel: '৮. ধাপ ৮: AR বিল ও ডেলিভারি',
    subtopics: [
      { id: 'sub-ar-store', label: '৮.১ স্টোর AR বিল (টাকা)' },
      { id: 'sub-ar-extras', label: '৮.২ বিভক্ত শিপমেন্ট ও ফি' },
      { id: 'sub-ar-cargo', label: '৮.৩ AR কার্গো বিল (ওজন)' },
      { id: 'sub-ar-handover', label: '৮.৪ পেমেন্ট ও হস্তান্তর' },
    ],
    chapterTitle: '৮. ধাপ ৮: কাস্টমার AR বিল, পেমেন্ট ও ডেলিভারি',
    intro: [
      { text: 'এখন ' },
      { text: 'কাস্টমার (Customer)', bold: true },
      { text: '-কে ' },
      { text: 'টাকা (BDT)', bold: true },
      { text: '-য় বিল করার, পেমেন্ট সংগ্রহ করার এবং প্যাকেজ হস্তান্তর করার সময়। প্রতিটি কাস্টমার বান্ডেলে দুই ধরনের বিল একসাথে যুক্ত থাকে: ' },
      { text: 'Store AR Bills', bold: true },
      { text: ' (পণ্যের জন্য) এবং ' },
      { text: 'AR Cargo Bill', bold: true },
      { text: ' (ওজনের জন্য)।' },
    ],
    subStore: {
      heading: '৮.১ স্টোর AR বিল (টাকায় পণ্যের মূল্য)',
      items: [
        [
          { text: 'Store Order # অনুযায়ী গ্রুপ:', bold: true },
          { text: ' প্রতিটি ' },
          { text: 'Customer + Store + Order #', bold: true },
          { text: ' অনুযায়ী Store AR Bill তৈরি হয় (ফলে Zara এবং H&M-এর পণ্য, অথবা দুটি আলাদা Store Order ID-র জন্য আলাদা স্পষ্ট বিল তৈরি হয়)।' },
        ],
        [
          { text: 'ড্রাফট ও প্রিন্ট কপি:', bold: true },
          { text: ' আপনি যেকোনো সময় একটি ' },
          { text: 'Draft', bold: true },
          { text: ' AR বিল তৈরি করে ' },
          { text: 'Print', bold: true },
          { text: ' ক্লিক করতে পারেন, যাতে কী কী অর্ডার করা হয়েছে এবং টাকায় তার দাম কত তা শেয়ার বা ডাউনলোড করা যায়।' },
        ],
        [
          { text: 'আসার পর চূড়ান্ত করা:', bold: true },
          { text: ' কেবল যে পণ্যগুলো প্রকৃতপক্ষে এসেছে এবং বান্ডেলে প্যাক করা হয়েছে, সেগুলোই পেমেন্টের জন্য চূড়ান্ত ও ইস্যু করা হয় (হারানো বা ক্ষতিগ্রস্ত পণ্য স্বয়ংক্রিয়ভাবে বাদ পড়ে যায়)।' },
        ],
        [
          { text: 'টাকায় দাম কীভাবে হিসাব হয়:', bold: true },
          { text: ' আসল স্টোর চেকআউট দাম + লাভের % + স্টোরের অতিরিক্ত খরচ (শিপিং/ট্যাক্স, প্রতি Order #-এ একবার যোগ হয়) × নির্বাচিত এক্সচেঞ্জ রেট।' },
        ],
      ],
    },
    subExtras: {
      heading: '৮.২ আলাদা শিপমেন্টে একই Order # (চার্জ কেবল একবারই হয়!)',
      intro: [
        { text: 'কখনো কখনো ' },
        { text: 'একই Store Order #', bold: true },
        { text: ' (যেমন ' },
        { text: '#ZR-9001', code: true },
        { text: ') থেকে পণ্যগুলো ' },
        { text: 'দুটি আলাদা কার্গো ফ্লাইটে', bold: true },
        { text: ' (ফ্লাইট ১ এবং ফ্লাইট ২) বাংলাদেশে আসে। সিস্টেম কীভাবে নিশ্চিত করে যে কাস্টমারের কাছ থেকে কখনোই দুইবার চার্জ নেওয়া হবে না:' },
      ],
      items: [
        [
          { text: '১ম শিপমেন্ট (প্রথম Store AR Bill):', bold: true },
          { text: ' প্রথম পণ্যটি আসার পর আপনি যখন ' },
          { text: '#ZR-9001', code: true },
          { text: '-এর জন্য ' },
          { text: '১ম Store AR Bill', bold: true },
          { text: ' তৈরি করেন, তখন স্টোরের ' },
          { text: 'শিপিং, ট্যাক্স ও অন্যান্য চার্জ', bold: true },
          { text: ' স্বয়ংক্রিয়ভাবে প্রি-ফিল হয়ে একবারই যোগ হয়।' },
        ],
        [
          { text: '২য় শিপমেন্ট (দ্বিতীয় Store AR Bill):', bold: true },
          { text: ' পরবর্তীতে ফ্লাইট ২-এ ' },
          { text: '#ZR-9001', code: true },
          { text: '-এর বাকি পণ্য এলে এবং আপনি ' },
          { text: '২য় Store AR Bill', bold: true },
          { text: ' তৈরি করলে, সিস্টেম দেখে ওই Order #-এর জন্য ইতিমধ্যে একটি Store AR Bill আছে — তাই স্টোরের শিপিং, ট্যাক্স ও অন্যান্য চার্জ স্বয়ংক্রিয়ভাবে ' },
          { text: '0', bold: true },
          { text: ' থাকে!' },
        ],
        [
          { text: 'আলাদা বান্ডেল ওজন:', bold: true },
          { text: ' প্রতিটি শিপমেন্ট/বান্ডেল ঢাকায় আলাদাভাবে ওজন করা হয়, তাই প্রতিটি বান্ডেল তার নিজস্ব ওজনের জন্য আলাদা ' },
          { text: 'AR Cargo Bill', bold: true },
          { text: ' পায়।' },
        ],
      ],
    },
    subCargo: {
      heading: '৮.৩ AR কার্গো বিল (টাকায় ওজনের চার্জ)',
      steps: [
        {
          segments: [
            { text: 'ধাপ ৭-এ বান্ডেল ওজন করার পর বান্ডেলে ' },
            { text: 'Create AR Cargo Bill', bold: true },
            { text: ' ক্লিক করুন।' },
          ],
        },
        {
          segments: [
            { text: 'সিস্টেম ' },
            { text: 'টাকা (BDT)', bold: true },
            { text: '-য় কার্গো চার্জ হিসাব করে: ' },
            { text: 'Bundle Weight (kg) × Rate per kg × Exchange Rate', code: true },
            { text: '।' },
          ],
        },
        {
          segments: [
            { text: 'AR Cargo Bill', bold: true },
            { text: ' স্বয়ংক্রিয়ভাবে বান্ডেলের ভেতরে কাস্টমারের ' },
            { text: 'Store AR Bills', bold: true },
            { text: '-এর সাথে একসাথে যুক্ত হয়ে যায়, যাতে কাস্টমার একটি স্পষ্ট মোট হিসাব দেখতে পান।' },
          ],
        },
      ],
    },
    subHandover: {
      heading: '৮.৪ পেমেন্ট ও কাস্টমারের কাছে চূড়ান্ত হস্তান্তর',
      steps: [
        {
          segments: [
            { text: 'বান্ডেলের ভেতরের AR বিলগুলোতে কাস্টমারের ' },
            { text: 'টাকা (BDT)', bold: true },
            { text: ' পেমেন্ট রেকর্ড করুন (সম্পূর্ণ বা আংশিক পেমেন্ট)।' },
          ],
        },
        {
          segments: [
            { text: 'প্যাক করা বক্সটি কাস্টমারের হাতে তুলে দিন এবং বান্ডেলে ' },
            { text: 'Handover / Delivered', bold: true },
            { text: ' পরিমাণ রেকর্ড করুন।' },
          ],
        },
        {
          segments: [{ text: 'একটি স্টোর অর্ডারের সব পণ্য বিল/ডেলিভারি (বা সমাধান) হয়ে গেলে অর্ডারটি সম্পূর্ণ হয়!' }],
        },
      ],
    },
  },
};

export interface StageBadgeItem {
  label: string;
  color: string;
  outline: boolean;
  desc: string;
}

export interface ManualOrdersCopy {
  tocLabel: string;
  subtopics: ManualSubtopic[];
  chapterTitle: string;
  subQty: {
    heading: string;
    intro: RichTextSegment[];
    stageBadges: StageBadgeItem[];
    tip: RichTextSegment[];
  };
  subEdit: {
    heading: string;
    items: RichTextSegment[][];
  };
  subCancel: {
    heading: string;
    items: RichTextSegment[][];
  };
}

export const MANUAL_ORDERS_COPY: Record<ManualLang, ManualOrdersCopy> = {
  en: {
    tocLabel: '9. Order Lines Quick Reference',
    subtopics: [
      { id: 'sub-qty', label: '9.1 Quantity Column' },
      { id: 'sub-edit', label: '9.2 Editing & Batches' },
      { id: 'sub-cancel', label: '9.3 Cancellations' },
    ],
    chapterTitle: '9. Order Lines, Batches & Stage Breakdown',
    subQty: {
      heading: '9.1 Reading the Quantity Column',
      intro: [
        { text: 'Each order line shows ' },
        { text: 'Need', bold: true },
        { text: ' (customer requested), ' },
        { text: 'Cart', bold: true },
        { text: ' (added to cart), and ' },
        { text: 'Ord', bold: true },
        { text: ' (total placed across all purchase batches), followed by color-coded ' },
        { text: 'Stage Breakdown', bold: true },
        { text: ' badges:' },
      ],
      stageBadges: [
        {
          label: 'Open Complaint',
          color: 'negative',
          outline: false,
          desc: 'Blocked in UK due to missing, damaged, wrong item, or lost parcel. Click to open Complaints drawer.',
        },
        {
          label: 'Unplaced',
          color: 'grey-7',
          outline: true,
          desc: 'Requested by customer but not yet placed in any purchase batch.',
        },
        {
          label: 'UK Pending',
          color: 'amber-8',
          outline: false,
          desc: 'Ordered from store, waiting to arrive and be scanned in UK Parcels.',
        },
        {
          label: 'UK Ready',
          color: 'positive',
          outline: false,
          desc: 'Received in Good condition in UK and available to manifest onto a Cargo flight.',
        },
        {
          label: 'In Flight',
          color: 'info',
          outline: false,
          desc: 'Manifested / in transit to BD (check-in or flight status in Shipments).',
        },
        {
          label: 'Cancelled',
          color: 'grey-6',
          outline: true,
          desc: 'Cancelled unplaced qty or post-checkout store cancellation.',
        },
        {
          label: 'Refunded',
          color: 'deep-orange-7',
          outline: true,
          desc: 'Resolved UK complaint refunded by store/supplier (triggers AP draft sync or Credit Note).',
        },
        {
          label: 'UK Lost',
          color: 'brown-6',
          outline: true,
          desc: 'Written-off UK loss from a resolved complaint.',
        },
      ],
      tip: [
        { text: 'Tip:', bold: true },
        { text: ' Click the ' },
        { text: '', icon: 'ph ph-info' },
        { text: ' icon next to the badges on any row to open the full breakdown popover (including BD Warehouse, Packed, Delivered, Cargo Lost, Local Damaged/Lost) summing to ' },
        { text: 'Needed', code: true },
        { text: '.' },
      ],
    },
    subEdit: {
      heading: '9.2 Editing Order Lines, Quantities & Batches',
      items: [
        [
          { text: 'Open Edit Drawer:', bold: true },
          { text: ' Click the ' },
          { text: 'Product', bold: true },
          { text: ' column on any row to open ' },
          { text: 'Edit order line', italic: true },
          { text: '. Here you can update ' },
          { text: 'Product name', bold: true },
          { text: ', ' },
          { text: 'Image URL', bold: true },
          { text: ', ' },
          { text: 'Customer order unit price', bold: true },
          { text: ', ' },
          { text: 'Order number', bold: true },
          { text: ', ' },
          { text: 'Tracking URL / ID', bold: true },
          { text: ', ' },
          { text: 'Supplier group', bold: true },
          { text: ', ' },
          { text: 'Fulfillment', bold: true },
          { text: ', and ' },
          { text: 'Ordered quantity', bold: true },
          { text: '.' },
        ],
        [
          { text: 'Inline Quick Edits:', bold: true },
          { text: ' On the row itself, you can directly change ' },
          { text: 'Currency', bold: true },
          { text: ', ' },
          { text: 'Order #', bold: true },
          { text: ', ' },
          { text: 'Tracking URL / Tracking ID', bold: true },
          { text: ', and ' },
          { text: 'Status', bold: true },
          { text: '. Entering Tracking IDs automatically syncs parcel rows for UK receiving.' },
        ],
        [
          { text: 'Add Items / Import Excel:', bold: true },
          { text: ' Filter by a specific request (via the ' },
          { text: 'Requests', bold: true },
          { text: ' tab or ' },
          { text: 'Filter & group', bold: true },
          { text: ') to unlock the ' },
          { text: 'Add item', bold: true },
          { text: ' and ' },
          { text: 'Import Excel', bold: true },
          { text: ' buttons in the header.' },
        ],
      ],
    },
    subCancel: {
      heading: '9.3 Cancellations',
      items: [
        [
          { text: 'Draft Requests:', bold: true },
          { text: ' Customers can only cancel items while their request is in ' },
          { text: 'draft', code: true },
          { text: ' status.' },
        ],
        [
          { text: 'Unplaced Cancellation (Post-Submit):', bold: true },
          { text: ' Once submitted, open ' },
          { text: 'Edit order line', italic: true },
          { text: ' and use the ' },
          { text: 'Unplaced cancellation', bold: true },
          { text: ' box to cancel remaining ' },
          { text: 'Unplaced', code: true },
          { text: ' units.' },
        ],
        [
          { text: 'Post-Checkout Store Cancel:', bold: true },
          { text: ' If a store cancels items after checkout (before UK parcel arrival), cancel them from the ' },
          { text: 'Split placements (batches)', bold: true },
          { text: ' section inside the Edit drawer.' },
        ],
      ],
    },
  },
  bn: {
    tocLabel: '৯. অর্ডার লাইন দ্রুত রেফারেন্স',
    subtopics: [
      { id: 'sub-qty', label: '৯.১ পরিমাণ (Quantity) কলাম' },
      { id: 'sub-edit', label: '৯.২ এডিট ও ব্যাচসমূহ' },
      { id: 'sub-cancel', label: '৯.৩ বাতিলকরণ (Cancellations)' },
    ],
    chapterTitle: '৯. অর্ডার লাইন, ব্যাচ ও ধাপের বিবরণ',
    subQty: {
      heading: '৯.১ পরিমাণ (Quantity) কলাম বোঝা',
      intro: [
        { text: 'প্রতিটি অর্ডার লাইনে ' },
        { text: 'Need', bold: true },
        { text: ' (কাস্টমার যতটুকু চেয়েছেন), ' },
        { text: 'Cart', bold: true },
        { text: ' (কার্টে যোগ করা হয়েছে) এবং ' },
        { text: 'Ord', bold: true },
        { text: ' (সব পারচেজ ব্যাচ মিলিয়ে মোট অর্ডার করা হয়েছে) দেখানো হয়, এবং এর পর রঙিন ' },
        { text: 'Stage Breakdown', bold: true },
        { text: ' ব্যাজ থাকে:' },
      ],
      stageBadges: [
        {
          label: 'Open Complaint',
          color: 'negative',
          outline: false,
          desc: 'মিসিং, ক্ষতিগ্রস্ত, ভুল পণ্য বা হারানো পার্সেলের কারণে UK-তে আটকে আছে। Complaints ড্রয়ার খুলতে ক্লিক করুন।',
        },
        {
          label: 'Unplaced',
          color: 'grey-7',
          outline: true,
          desc: 'কাস্টমার রিকোয়েস্ট করেছেন, কিন্তু এখনো কোনো পারচেজ ব্যাচে অর্ডার করা হয়নি।',
        },
        {
          label: 'UK Pending',
          color: 'amber-8',
          outline: false,
          desc: 'স্টোর থেকে অর্ডার করা হয়েছে, পৌঁছানো এবং UK Parcels-এ স্ক্যান হওয়ার অপেক্ষায় আছে।',
        },
        {
          label: 'UK Ready',
          color: 'positive',
          outline: false,
          desc: 'UK-তে Good অবস্থায় পাওয়া গেছে এবং কার্গো ফ্লাইটে তোলার জন্য প্রস্তুত।',
        },
        {
          label: 'In Flight',
          color: 'info',
          outline: false,
          desc: 'ফ্লাইটে তোলা হয়েছে / বাংলাদেশে আসার পথে (Shipments-এ চেক-ইন বা ফ্লাইট স্ট্যাটাস দেখুন)।',
        },
        {
          label: 'Cancelled',
          color: 'grey-6',
          outline: true,
          desc: 'বাতিল হওয়া আনপ্লেসড পরিমাণ অথবা চেকআউটের পর স্টোর কর্তৃক বাতিলকৃত।',
        },
        {
          label: 'Refunded',
          color: 'deep-orange-7',
          outline: true,
          desc: 'সমাধান হওয়া UK অভিযোগের বিপরীতে স্টোর/সাপ্লায়ার টাকা ফেরত দিয়েছে (AP ড্রাফট সিঙ্ক বা Credit Note তৈরি করে)।',
        },
        {
          label: 'UK Lost',
          color: 'brown-6',
          outline: true,
          desc: 'সমাধান হওয়া অভিযোগ থেকে রাইট-অফ করা UK ক্ষতি।',
        },
      ],
      tip: [
        { text: 'টিপস:', bold: true },
        { text: ' যেকোনো সারির ব্যাজগুলোর পাশে থাকা ' },
        { text: '', icon: 'ph ph-info' },
        { text: ' আইকনে ক্লিক করলে সম্পূর্ণ হিসাবের পপওভার খুলবে (BD Warehouse, Packed, Delivered, Cargo Lost, Local Damaged/Lost সহ), যার মোট যোগফল হবে ' },
        { text: 'Needed', code: true },
        { text: '।' },
      ],
    },
    subEdit: {
      heading: '৯.২ অর্ডার লাইন, পরিমাণ ও ব্যাচ এডিট করা',
      items: [
        [
          { text: 'Edit ড্রয়ার খোলা:', bold: true },
          { text: ' যেকোনো সারির ' },
          { text: 'Product', bold: true },
          { text: ' কলামে ক্লিক করলে ' },
          { text: 'Edit order line', italic: true },
          { text: ' খুলবে। এখানে আপনি ' },
          { text: 'Product name', bold: true },
          { text: ', ' },
          { text: 'Image URL', bold: true },
          { text: ', ' },
          { text: 'Customer order unit price', bold: true },
          { text: ', ' },
          { text: 'Order number', bold: true },
          { text: ', ' },
          { text: 'Tracking URL / ID', bold: true },
          { text: ', ' },
          { text: 'Supplier group', bold: true },
          { text: ', ' },
          { text: 'Fulfillment', bold: true },
          { text: ' এবং ' },
          { text: 'Ordered quantity', bold: true },
          { text: ' আপডেট করতে পারবেন।' },
        ],
        [
          { text: 'সরাসরি সারিতে দ্রুত এডিট:', bold: true },
          { text: ' সারির ভেতরেই আপনি সরাসরি ' },
          { text: 'Currency', bold: true },
          { text: ', ' },
          { text: 'Order #', bold: true },
          { text: ', ' },
          { text: 'Tracking URL / Tracking ID', bold: true },
          { text: ' এবং ' },
          { text: 'Status', bold: true },
          { text: ' পরিবর্তন করতে পারবেন। Tracking ID দিলে UK রিসিভিংয়ের জন্য পার্সেল সারি স্বয়ংক্রিয়ভাবে সিঙ্ক হয়ে যায়।' },
        ],
        [
          { text: 'আইটেম যোগ / Excel ইম্পোর্ট:', bold: true },
          { text: ' হেডারে ' },
          { text: 'Add item', bold: true },
          { text: ' এবং ' },
          { text: 'Import Excel', bold: true },
          { text: ' বাটন আনলক করতে (' },
          { text: 'Requests', bold: true },
          { text: ' ট্যাব বা ' },
          { text: 'Filter & group', bold: true },
          { text: '-এর মাধ্যমে) একটি নির্দিষ্ট রিকোয়েস্ট দিয়ে ফিল্টার করুন।' },
        ],
      ],
    },
    subCancel: {
      heading: '৯.৩ বাতিলকরণ (Cancellations)',
      items: [
        [
          { text: 'Draft রিকোয়েস্ট:', bold: true },
          { text: ' কাস্টমাররা কেবল তাদের রিকোয়েস্ট ' },
          { text: 'draft', code: true },
          { text: ' অবস্থায় থাকাকালীনই আইটেম বাতিল করতে পারেন।' },
        ],
        [
          { text: 'Unplaced বাতিল (সাবমিটের পর):', bold: true },
          { text: ' সাবমিট হয়ে গেলে ' },
          { text: 'Edit order line', italic: true },
          { text: ' খুলুন এবং বাকি থাকা ' },
          { text: 'Unplaced', code: true },
          { text: ' ইউনিটগুলো বাতিল করতে ' },
          { text: 'Unplaced cancellation', bold: true },
          { text: ' বক্স ব্যবহার করুন।' },
        ],
        [
          { text: 'চেকআউটের পর স্টোর বাতিল:', bold: true },
          { text: ' চেকআউটের পর (UK পার্সেল পৌঁছানোর আগে) স্টোর কোনো আইটেম বাতিল করলে, Edit ড্রয়ারের ভেতরের ' },
          { text: 'Split placements (batches)', bold: true },
          { text: ' অংশ থেকে সেগুলো বাতিল করুন।' },
        ],
      ],
    },
  },
};
