function setupTour() {
  const tablist = document.querySelector(".tour-tabs");
  const tabs = [...tablist.querySelectorAll("button")];

  function selectTab(selected) {
    for (const tab of tabs) {
      const isSelected = tab === selected;
      tab.setAttribute("aria-selected", String(isSelected));
      tab.tabIndex = isSelected ? 0 : -1;
      document.getElementById(tab.getAttribute("aria-controls")).hidden = !isSelected;
    }
  }

  tablist.setAttribute("role", "tablist");
  for (const tab of tabs) {
    const panel = document.getElementById(tab.getAttribute("aria-controls"));
    tab.setAttribute("role", "tab");
    panel.setAttribute("role", "tabpanel");
    panel.setAttribute("aria-labelledby", tab.id);
    panel.tabIndex = 0;

    tab.addEventListener("click", () => selectTab(tab));
  }

  tablist.addEventListener("keydown", (event) => {
    const current = tabs.indexOf(event.target);
    let next;

    switch (event.key) {
      case "ArrowRight":
        next = (current + 1) % tabs.length;
        break;
      case "ArrowLeft":
        next = (current + tabs.length - 1) % tabs.length;
        break;
      case "Home":
        next = 0;
        break;
      case "End":
        next = tabs.length - 1;
        break;
      default:
        return;
    }

    event.preventDefault();
    selectTab(tabs[next]);
    tabs[next].focus();
  });

  selectTab(tabs[0]);
  tablist.hidden = false;
}

function setupSampleSearch() {
  const songs = [
    ["After the Violet Hour", "Lina Vale"],
    ["Highway 17", "Pacific Radio"],
    ["Weightless", "Indigo Tides"],
    ["Shadow on the Dunes", "Yazan Karim", "يزن كريم"],
    ["حبيبي يا ليل", "يزن كريم", "7abibi ya leil habibi yazan karim"],
    ["Wildflowers", "Lina Vale"],
    ["Moonwake", "Indigo Tides"],
    ["حبيبي", "نور سليم", "7abibi habibi nour salim"],
    ["The Last Side", "Pacific Radio"],
  ];

  const normalize = (value) => value
    .toLowerCase()
    .normalize("NFKD")
    .replace(/[\p{M}ـ]/gu, "")
    .replace(/[أإآٱ]/gu, "ا")
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim();

  const searchableSongs = songs.map(([title, artist, aliases = ""]) => ({
    title,
    artist,
    key: normalize([title, artist, aliases].join(" ")),
  }));

  const input = document.getElementById("demo-query");
  const results = document.getElementById("search-results");
  const status = document.getElementById("result-count");
  const empty = document.getElementById("empty-results");

  function trackText(text, className) {
    const element = document.createElement("bdi");
    element.className = className;
    element.textContent = text;
    element.lang = /^\p{Script=Arabic}/u.test(text) ? "ar" : "en";
    return element;
  }

  function renderResults() {
    const terms = normalize(input.value).split(" ");
    const matches = searchableSongs.filter(({ key }) => terms.every((term) => key.includes(term)));
    const rows = matches.map(({ title, artist }) => {
      const row = document.createElement("li");
      row.append(trackText(title, "track-title"), trackText(artist, "track-artist"));
      return row;
    });

    results.replaceChildren(...rows);
    results.scrollTop = 0;
    empty.hidden = matches.length > 0;
    status.textContent = matches.length === 1 ? "1 matching song" : `${matches.length} matching songs`;
  }

  input.addEventListener("input", renderResults);
  for (const example of document.querySelectorAll(".examples button")) {
    example.addEventListener("click", () => {
      input.value = example.dataset.query;
      renderResults();
    });
  }
  renderResults();
  document.querySelector(".demo-controls").hidden = false;
}

setupTour();
setupSampleSearch();
