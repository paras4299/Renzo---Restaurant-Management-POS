# Renzo POS v2.2: kya badla

> Base: aapka latest source (design_system wala, Oct build). Is version me pichle
> v2.1 ke saare important fixes bhi shaamil hain.

## Install se pehle
1. `renzo_pos.db` ka backup lo.
2. App khulte hi DB apne aap v23 → v24 ho jaata hai. Koi data delete nahi hota, sirf naye
   columns aur ek audit table add hote hain.
3. Exe copy karte waqt `renzo_pos.db`, `logs` aur `sqlite3.dll` ko replace mat karna.

## 1. Captain app ke orders aur sale ab sahi save hote hain
- **Captain settle hamesha fail ho raha tha.** Code `rowid` padhta tha lekin query me select
  nahi karta tha, isliye transaction roll back ho jaata tha. Captain se settle kiye bill sales
  me aate hi nahi the. Ab fix hai.
- **POS settle crash** (`Null is not a subtype of int`, home_screen line 1670) bhi isi wajah se
  tha. Ye bhi fix hai.
- Ek table ke saare orders (captain + POS) settle ya bill print par **ek bill** me merge hote
  hain: ek bill number, ek total. KOT history move hoti hai, delete nahi hoti.
- Har settle par bill number assign hota hai (ab 0 nahi), aur settle ka time aur paid amount
  save hota hai.
- Bill print par **final amount (discount / GST / delivery ke baad)** save hota hai, isliye
  report me asli sale dikhti hai.
- Raat 12 baje ke baad saare khule orders apne aap **CASH me settle** ho jaate the (unpaid
  printed bills bhi). Ab sirf 20 ghante se purane bhoole hue orders close hote hain, aur
  unka payment mode badla nahi jaata.
- Captain ka doosra order running table par aane se timer 0 ho jaata tha. Ab fix hai.
- Captain "Print Bill" ab printed orders bhi shaamil karta hai aur asli bill number chhaapta hai.
- Captain update / transfer ab printed bill ko bhi saath le jaata hai. KOT history delete
  nahi hoti.

## 2. Bill print ke baad bhi item add / kam / remove
- Printed table par +, − aur delete kaam karte hain. Kitchen me gaya item hatane se pehle
  confirm puchta hai.
- Naye items ke liye settle panel me **KOT** button aata hai. "Save & Print" ka naam badal ke
  **"Update & Print"** ho jaata hai (bill number wahi rehta hai).
- Settle karte waqt items badle hue hon to confirm karke nayi total se settle hota hai.
- Har add/remove ka record `order_item_changes` me rehta hai. Reports me
  "Edited after print" filter hai.
- Print ke time diya discount / delivery settle par wapas load ho jaata hai.
- KOT / KOT & Print se running table par items jodne par **do KOT record** bante the
  (auto + manual). Ab ek hi banta hai.

## 3. Reports (naya) + Print / PDF
- Overview, Bills, Item-wise (category → item → variants), Category-wise.
- Overview me Order Taken By (POS ya kaun sa captain), Day-wise, Payment, Hour-wise.
- "Uncategorized" fix: Half/Full jaise variant items aur delete/re-import hue items bhi
  sahi category me dikhte hain.
- **Print / PDF button:** kya chhapna hai wo khud select karo:
  - Preset **"Item name + Qty only"**, ya "Full day-end report".
  - Sections: Summary, Payment, Taken by, Day-wise, Category, Item list, Bill list.
  - Item columns: Item name, Qty, Rate, Amount. Category-wise grouping, variants, sort
    (qty / name / amount).
  - Sirf chuni hui categories bhi chhaap sakte ho (jaise sirf Pizza).
  - **Print on bill printer** (58/80 mm) ya **Save PDF** (A4, save hote hi khul jaata hai).

## 4. Settings: naya design
- Saaf sidebar: Restaurant (General, Menu, Tables), Staff & Devices (Captains, Printers).
- Saare tabs me ek jaisi white cards, normal switches, ek hi brand colour. Rang-birangi
  gradient headers hata diye.
- Menu: "Import & tools" ek menu me (CSV, PDF, translations, reorder, clean, delete).
  Translation aur font cards ab ek collapsible panel me hain, isliye items turant dikhte hain.
- Settings kholne par Printer tab khul jaata tha (comment me General likha tha). Ab
  General khulta hai.

## 5. Aur fixes
- Payment mode 'upi' / 'part' / 'not_paid' hone par order list crash hoti thi. Ab safe
  parsing hai.
- KOT panel me shaam 6:30 ke baad ke KOT gayab ho jaate the (timezone bug). Ab fix hai.
- Orders panel ka "✓" aur Orders screen ka settle bhi ab wahi shared settle logic use
  karte hain (bill number, amount aur table merge sab sahi).
- Pickup / delivery ka purana order Recent se kholke items badalne par naya duplicate
  order banta tha. Ab wahi order update hota hai.
- GitHub build me ab unit tests bhi chalte hain.
