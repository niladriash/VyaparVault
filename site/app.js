(() => {
  const REPO = 'niladriash/VyaparVault';
  const API_URL = `https://api.github.com/repos/${REPO}/releases/latest`;
  const FALLBACK_URL = `https://github.com/${REPO}/releases/latest`;

  // Theme toggle (persisted in localStorage)
  const root = document.documentElement;
  const toggleBtn = document.getElementById('theme-toggle');
  const icon = document.getElementById('theme-icon');
  const saved = localStorage.getItem('vv_theme');
  if (saved === 'light' || saved === 'dark') {
    root.setAttribute('data-theme', saved);
  }
  const syncIcon = () => {
    if (icon) {
      icon.textContent = root.getAttribute('data-theme') === 'light' ? '☾' : '☀';
    }
  };
  syncIcon();
  toggleBtn?.addEventListener('click', () => {
    const next = root.getAttribute('data-theme') === 'light' ? 'dark' : 'light';
    root.setAttribute('data-theme', next);
    localStorage.setItem('vv_theme', next);
    syncIcon();
  });

  // Copy SHA-256 verification command
  const copyBtn = document.getElementById('copy-sha');
  const shaCmd = document.getElementById('sha-cmd');
  copyBtn?.addEventListener('click', async () => {
    const text = shaCmd?.textContent?.trim() ?? '';
    if (!text) return;
    try {
      await navigator.clipboard.writeText(text);
      const prev = copyBtn.textContent;
      copyBtn.textContent = 'Copied!';
      setTimeout(() => { copyBtn.textContent = prev; }, 1600);
    } catch {
      copyBtn.textContent = 'Select & Copy';
    }
  });

  // Hydrate latest GitHub release metadata & direct EXE link
  const allowedHosts = new Set([
    'github.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
  ]);
  const safeHref = (raw) => {
    try {
      const u = new URL(raw);
      return u.protocol === 'https:' && allowedHosts.has(u.host) ? u.href : FALLBACK_URL;
    } catch {
      return FALLBACK_URL;
    }
  };

  fetch(API_URL, { headers: { Accept: 'application/vnd.github+json' } })
    .then((res) => (res.ok ? res.json() : null))
    .then((data) => {
      if (!data || typeof data.tag_name !== 'string') return;
      const tag = data.tag_name.trim();
      const assets = Array.isArray(data.assets) ? data.assets : [];
      const exe = assets.find((a) => typeof a?.name === 'string' && a.name.toLowerCase().endsWith('.exe'));
      const sums = assets.find((a) => typeof a?.name === 'string' && a.name.toUpperCase() === 'SHA256SUMS.TXT');

      const pillText = document.getElementById('pill-text');
      const mockVer = document.getElementById('mock-version');
      const heroDl = document.getElementById('hero-download');
      const navDl = document.getElementById('nav-download');
      const stepDl = document.getElementById('step-download');
      const heroMeta = document.getElementById('hero-asset-meta');
      const sumsLink = document.getElementById('checksums-link');
      const releasePill = document.getElementById('release-pill');

      if (pillText) pillText.textContent = `Latest Release • ${tag} • Apache-2.0 Free Forever`;
      if (mockVer) mockVer.textContent = tag;
      if (releasePill && data.html_url) releasePill.href = safeHref(data.html_url);

      if (exe?.browser_download_url) {
        const dlUrl = safeHref(exe.browser_download_url);
        if (heroDl) heroDl.href = dlUrl;
        if (navDl) navDl.href = dlUrl;
        if (stepDl) stepDl.href = dlUrl;
        const sizeMb = typeof exe.size === 'number' ? ` • ${(exe.size / (1024 * 1024)).toFixed(1)} MB` : '';
        if (heroMeta) heroMeta.textContent = `${exe.name}${sizeMb}`;
        if (shaCmd) shaCmd.textContent = `Get-FileHash -Algorithm SHA256 .\\${exe.name}`;
      }
      if (sums?.browser_download_url && sumsLink) {
        sumsLink.href = safeHref(sums.browser_download_url);
      }
    })
    .catch(() => {
      // Offline or GitHub API rate-limited: static fallback links remain active.
    });
})();
