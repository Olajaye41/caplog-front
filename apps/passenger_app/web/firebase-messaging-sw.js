importScripts('https://www.gstatic.com/firebasejs/10.12.4/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.12.4/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: "AIzaSyB-VZCknR5H4x_f5Q6GhtMGlgq_RpSgcxY",
  authDomain: "uplifted-logic-484210-e0.firebaseapp.com",
  projectId: "uplifted-logic-484210-e0",
  storageBucket: "uplifted-logic-484210-e0.firebasestorage.app",
  messagingSenderId: "654935455660",
  appId: "1:654935455660:web:c6954214086210f549ac09",
  measurementId: "G-GMXBXPM438"
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage((payload) => {
  console.log('[firebase-messaging-sw.js] Received background message ', payload);
  const notificationTitle = payload.notification?.title || 'New Message';
  const notificationOptions = {
    body: payload.notification?.body || 'You have a new update.',
    icon: '/icons/Icon-192.png'
  };

  self.registration.showNotification(notificationTitle, notificationOptions);
});
