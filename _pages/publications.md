---
layout: page
permalink: /publications/
title: publications

years: [2027,2026,2025,2024,2023,2022,2021,2020,2019,2018,2017,2016,2015,2014,2013,2012,2011,2010,2009,2008,2007,2006,2005,2004,2003,2002,2001,2000,1999,1998,1997,1996,1995,1994,1993,1992,1991,1990,1989,1988,1987]
---

Each count is the highest reported by [Google Scholar](https://scholar.google.com/citations?user={{ site.scholar_userid }}), [Semantic Scholar](https://www.semanticscholar.org/author/1703522), or [OpenAlex](https://openalex.org/A5068275639).

{% for y in page.years %}
  <h3 class="year">{{y}}</h3>
  {% bibliography -f papers -q @*[year={{y}}]* %}
{% endfor %}
