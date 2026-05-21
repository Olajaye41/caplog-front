importScripts('https://www.gstatic.com/firebasejs/10.12.4/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.12.4/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyB5YfIkxKVeHhMLgVXPEcK0HYMMMRVhnPQ',
  authDomain: 'ridehbub.firebaseapp.com',
  projectId: 'ridehbub',
  storageBucket: 'ridehbub.firebasestorage.app',
  messagingSenderId: '844131204330',
  appId: '1:844131204330:web:d7b8f938523d3ca883ab93',
  measurementId: 'G-R1V0X5PNTT',
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage((payload) => {
  const notification = payload.notification || {};
  const title = notification.title || 'Notification';
  const options = {
    body: notification.body,
    icon: notification.icon || '/icons/Icon-192.png',
    data: payload.data || {},
  };
  self.registration.showNotification(title, options);
});
