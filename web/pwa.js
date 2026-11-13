// The browser owns installation. Keep its prompt until a user chooses Install.
(() => {
  let installPrompt = null;
  const installed = () => window.matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
  const help = (message) => {
    const dialog = document.getElementById('pwa-install-dialog');
    document.getElementById('pwa-install-message').textContent = message;
    if (!dialog.open) dialog.showModal();
  };
  window.addEventListener('beforeinstallprompt', (event) => {
    event.preventDefault();
    installPrompt = event;
  });
  window.addEventListener('appinstalled', () => {
    installPrompt = null;
    document.getElementById('pwa-install-dialog').close();
  });
  window.ajadicoInstall = async () => {
    if (installed()) {
      help('Ajadico is already running as an installed app.');
      return;
    }
    if (!installPrompt) {
      help('If you are using a browser inside another app, open Ajadico in Chrome, Edge or Safari first. Then follow the steps below.');
      return;
    }
    const prompt = installPrompt;
    installPrompt = null;
    try {
      await prompt.prompt();
      await prompt.userChoice;
    } catch (_) {
      help('Your browser could not open the install prompt. Use the browser menu or the steps below.');
    }
  };
})();
