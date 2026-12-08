# Renzo POS v2.1: kya badla

## Build karne se pehle (zaroori)
1. Jo PC chal raha hai, usse **`renzo_pos.db` ki copy** kahin safe jagah rakh lo (backup).
2. Is folder me: `flutter pub get` chalao, phir `flutter build windows --release`.
3. `build\windows\x64\runner\Release\` ki saari files purane exe wale folder me copy karo.
   `renzo_pos.db` aur `logs` folder ko **replace mat karna**.
4. App khulte hi database apne aap update ho jaata hai (v23 → v24). Isme koi data delete nahi hota,
   sirf naye columns aur ek audit table add hote hain.

> Note: ye code July wale source par bana hai. October build me jo cheezein alag se add hui thi
> (bill ka Gujarati/Hindi translation, naya design system, structured logs) wo is code me nahi hain.

## 1. Table ka timer (minutes) 0 se restart nahi hoga
- Timer us waqt se chalta hai jab table pehli baar occupy hua.
- Item add karne, KOT bhejne, bill print karne, captain se order aane, ya table change/merge karne par
  timer reset nahi hota. Settle hone par hi table blank hota hai.

## 2. Bill print ke baad bhi item add/remove/qty change
- Table kholne par (tap, eye icon, Recent, kahin se bhi) **poora saved order** DB se load hota hai.
- Har stage par +, −, qty edit aur delete kaam karte hain: KOT se pehle, KOT ke baad, bill print ke baad.
- Jo item kitchen me ja chuka hai ya bill par hai, use hatane se pehle confirm dialog aata hai.
- Har line par "NEW" / "+2 unsaved" / "−1 unsaved" tag dikhta hai, aur upar banner batata hai ki
  Bill #N print hua hai ya badla hai. "Undo" se saved order wapas aa jaata hai.
- Bill print ke baad items badle to:
  - **KOT & Print** se sirf naye items kitchen jaate hain. Hataye gaye items ka "CANCEL" KOT bhi chhapta hai.
  - **Update & Reprint** se updated bill **usi bill number** ke saath chhapta hai.
  - **Settle** nayi total ke saath hota hai (pehle confirm puchta hai).
- Har add/remove `order_item_changes` me record hota hai (kab, kya, print ke baad ya pehle).
  Reports me "Edited after print" filter se ye bills dikh jaate hain.
- Saare save ek transaction me hote hain: ya poora save hoga, ya kuch nahi. Double-click se do baar save nahi hota.
- Order load hone tak buttons band rehte hain, taaki adhe load hue cart se saved order overwrite na ho.

## 3. Reports (naya)
- **Overview**: Net sales, bills, average bill, items sold, discount, tax, order type, payment mode,
  hour-wise sales, top categories, top items.
- **Bills**: har settled bill (number, time, table, items, payment, amount). Bill, table, customer ya
  item se search, payment filter, "Edited after print" filter. Bill par click karne se items, discount/tax
  aur item changes ki history dikhti hai.
- **Item-wise**: category select karo (jaise Pizza), to har pizza kitna bika (qty, bills, average price,
  amount, share) dikhta hai. Variants (Half/Full, 7"/9") alag-alag bhi dekh sakte ho.
- **Category-wise**: har category ka total aur share.
- Period: Today, Yesterday, Last 7 days, This month, Last month, Custom.

## 4. "Uncategorized" fix
- Variant items `itemId_full`, `itemId_9_inch` jaise ID se save hote the, isliye report unhe menu se
  match nahi kar paati thi. Aapke data me 2,299 lines (₹4.59 lakh) isi wajah se Uncategorized me thi.
- Ab item pehle ID se, phir ID prefix (variant) se, phir naam se match hota hai. Purana data bhi sahi
  category me dikhta hai. Jo item menu se delete ho chuka hai, wo "Other / Deleted items" me dikhta hai.

## 5. Settings: naya design
- Left side navigation: Menu, Tables, Captains, Printers, Business & Tax.
- Menu: search box, categories collapse ho sakti hain, variants price ke saath, "More" menu
  (CSV/PDF import, reorder, clean, delete all).
- Tables: section cards, har table free hai ya in use, ye dikhta hai.
- Captains: initials avatar, Enable/Disable switch, delete se pehle confirm, duplicate username block.
- Printers: printer cards me Setup/Test, auto-print, KOT copies (1/2/3), paper width aur text size.
- Business & Tax: restaurant details, GST (5/12/18 quick chips, valid % check), language, danger zone,
  aur neeche "Save Changes" bar (unsaved changes dikhata hai). GST % field ka cursor-jump bug bhi fix hai.

## 6. Baaki bug fixes
- **Settle crash** (`Null is not a subtype of int`) aur **bill number 0** wala bug: settle par bill number
  hamesha assign hota hai.
- **Quantity crash**: DB me quantity REAL (1.0) save hoti hai aur code `as int` karta tha. Saare jagah safe
  conversion lagaya, aur 0.5 jaisi quantity ab cut nahi hoti.
- **UPI / Part / Not Paid** se settle kiye bill order list ko crash kar dete the. Ab safe parsing hai.
- Captain app se naya order aane par purana **print hua unpaid bill apne aap "cash" me settle** ho jaata
  tha. Ab aisa nahi hota: naye items usi bill me jud jaate hain aur bill reprint maangta hai.
- Captain "Print Bill" random bill number chhaapta tha. Ab asli bill number chhapta hai.
- Pickup/parcel auto-bill par KOT number ki jagah bill number chhapta hai.
- Change Table: printed bill bhi move hota hai aur timer saath jaata hai.
- Merge Table: printed orders, KOTs aur parcel/note sahit poora order merge hota hai, ek bill banta hai.
- Orders screen se settle karne par poori table settle hoti hai (sirf ek order nahi).
- KOT panel me shaam 6:30 ke baad ke KOT gayab ho jaate the (timezone bug). Fix ho gaya.
  Print hue KOT panel se hat jaate hain.
- KOT detail me galat din ka KOT khulta tha (KOT number roz reset hota hai). Ab sahi KOT khulta hai.
- Tables natural order me dikhte hain (T2, T10 ke pehle).
- Jo error kahin pakda nahi jaata, wo ab `logs\renzo_crash.log` me likha jaata hai, taaki problem ka pata chal sake.
- Database index add kiye, taaki reports aur 3 second wala home refresh fast rahe.
