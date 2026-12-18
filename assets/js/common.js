document.querySelectorAll('a[aria-controls^="abstract-"]').forEach(link => {
    const dialog = document.getElementById(link.getAttribute('aria-controls'));
    if (!dialog || !dialog.showModal) return;

    link.addEventListener('click', event => {
        event.preventDefault();
        dialog.showModal();
        dialog.scrollTop = 0;
    });
});
