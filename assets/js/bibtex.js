(() => {
  const dialog = document.getElementById('bibtex-dialog');
  if (!dialog || !dialog.showModal) return;

  const text = dialog.querySelector('textarea');
  const download = dialog.querySelector('a');
  const status = dialog.querySelector('[role="status"]');

  document.querySelectorAll('a[aria-controls="bibtex-dialog"]').forEach(link => {
    link.addEventListener('click', event => {
      if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
      text.value = decodeURIComponent(link.href.slice(link.href.indexOf(',') + 1));
      download.href = link.href;
      download.download = link.download;
      status.textContent = '';
      dialog.showModal();
      text.scrollTop = 0;
      event.preventDefault();
    });
  });

  dialog.querySelector('button[type="button"]').addEventListener('click', async () => {
    try {
      await navigator.clipboard.writeText(text.value);
      status.textContent = 'Copied to clipboard.';
    } catch {
      text.focus();
      text.select();
      status.textContent = 'Text selected. Press Ctrl+C or ⌘C to copy.';
    }
  });
})();
