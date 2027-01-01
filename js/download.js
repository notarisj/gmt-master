// Says which version the Download buttons get, and how large it is. They work without this.
const files = { "GMT-Master.zip": "app-details", "GMT-Master-Screen-Saver.zip": "saver-details" };

try {
  const answer = await fetch("https://api.github.com/repos/notarisj/gmt-master/releases/latest");
  if (!answer.ok) throw new Error(`GitHub answered ${answer.status}`);
  const { tag_name: tag, assets } = await answer.json();
  for (const { name, size } of assets) {
    if (!files[name]) continue;
    const megabytes = new Intl.NumberFormat("en", { maximumFractionDigits: 1 }).format(size / 1e6);
    document.getElementById(files[name]).textContent = `Version ${tag.replace(/^v/, "")}, ${megabytes} MB`;
  }
} catch (error) {
  console.warn(error);
}
