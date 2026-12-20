# Elite 0x10 - GAL-TEL Contracts Guide

Trading is not the only way to make a living. GAL-TEL is a contracts exchange you can reach from any station, where all kinds of work are offered anonymously. Please note that GAL-TEL only provides the marketplace and the connection, and accepts no responsibility for anything that happens afterwards. You are advised to read the small print.

Press <kbd>F2</kbd> whilst docked to access GAL-TEL.

Jobs fall into three tracks: **Courier**, **Bounty Hunter** and **Covert**. Each track has its own standing that increases as related contracts are completed. Higher standing leads to better offers and longer, more challenging routes. The Covert track also has classified work, but those clients only hire commanders who have built up standing as a courier or a bounty hunter first.

## At a glance

- <kbd>F2</kbd> whilst docked opens the board.

- You need a combat rating of **Poor** or better to see any work. Classified work also needs **Average**.

- You hold **one contract at a time**.

- The whole fee is paid **on completion**. There is no advance.

- Every contract has a **deadline** on the game clock. Miss it and you are paid nothing and lose standing in that track.

- Each request is written in the **voice of the issuing station's government**, so the same job reads very differently in an anarchy and in a corporate state.

## Dialling GAL-TEL

<kbd>F2</kbd> dials GAL-TEL. Link speed varies with the system's technology level, so be patient. Once connected, the board lists any offers open to you, provided your combat rating is high enough.

The board can also be empty simply because nothing is on offer. It stays the same until you travel to another system, make kills or accept a contract, or until your legal record or standings change.

<p align="center">
  <img src="images/contracts-board.png" width="45%" alt="The GAL-TEL board with two offers: freight to Larais and a patrol at Tionisla">
</p>

Each row is one offer:

| Column | What it shows |
| --- | --- |
| TYPE | What type of job the contract is. Classified work shows only `CLASSIFD`. For further details on the contract, access the detail screen. |
| SYSTEM | The destination. |
| EXPIRES | The time allowed, in game hours to a tenth. |
| OFFER | The fee, paid on completion. `N/A` means you cannot take it right now; its detail screen says why. |

If you hold a contract, it is always the first row, with its job type in a different colour. Its EXPIRES is the time you have left, and its OFFER is the fee you will be paid. In the screen below, the freight contract has been accepted, so the patrol shows `N/A`: a commander can only hold one contract at a time.

<p align="center">
  <img src="images/contracts-board-held.png" width="45%" alt="The same board with the freight job held: its label is light cyan, and the patrol shows N/A">
</p>

At the foot of the board:

- **Stardate** is the game clock, which only runs whilst you're in flight.

- **Courier, Bounty, Covert** show your tier in each track.

### Keys

| Key | On the board | On a detail screen |
| --- | --- | --- |
| <kbd>&uarr;</kbd> <kbd>&darr;</kbd> | Move the highlight bar over the rows. | Move the highlight bar over the menu. |
| <kbd>&rarr;</kbd> or <kbd>RETURN</kbd> | Open the row's detail screen. | Choose the highlighted menu item. |
| <kbd>&larr;</kbd> | | Back to the board. |

The detail screen's menu has three items:

- **Accept** (or **Abandon**, for the contract you hold) asks you to confirm: press <kbd>&rarr;</kbd>, <kbd>RETURN</kbd> or <kbd>Y</kbd>, or any other key to back out. If the job cannot be taken, the menu shows why and Accept does nothing.

- **View Route** shows the galactic chart with the cursor already on the contract's target system. Use <kbd>1</kbd> to plot a safer route that avoids anarchic systems or <kbd>2</kbd> for the shortest. <kbd>F2</kbd> takes you back to the contract.

- **Return** goes back to the board.

If you move the cursor off the target system on either chart, pressing <kbd>W</kbd> puts the cursor back on it, docked or in flight.

## The detail screen

<p align="center">
  <img src="images/contracts-detail.png" width="45%" alt="The detail screen for the freight job to Larais, with the request in a dictatorship's voice">
</p>

The title row shows the job's label and its headline. Below it:

- **To:** the destination, with the number of jumps on the route and its length in light years.

- **Expires:** the time allowed, and **Offer:** the fee (or **Pays:** for the contract you hold).

- What the job involves: **Cargo:**, **Passenger:**, **Target:**, **Kills:** or **Survey:**, marked ", illegal" for smuggling work. A classified job's name is in the title instead.

- For the contract you hold, its progress: kills or survey hours done, a target at large or destroyed, a canister adrift, recovered or destroyed, a passenger waiting or aboard.

Below that is the request itself. The galaxy is large and diverse, and so are the people posting work: some ask politely, some give orders. GAL-TEL does not moderate any offers.

## Accepting a contract

You can accept an offer if:

- You hold no other contract (otherwise: "contract in hand").

- For a diplomatic pouch, your legal record is clean (otherwise: "record not clean").

- For a passenger, a VIP or a fugitive, your hold has no cargo sold by the tonne (otherwise: "hold not empty"). Gold, platinum, gem-stones and alien items can stay aboard with a passenger.

- For freight, express or contraband, there is room in the hold for it (otherwise: "no room in the hold").

- For classified work, you meet the client's minimum tier (otherwise: "below the client's minimum"; see [Covert track](#covert-track)).

Your legal record also decides what you are offered. Smuggling work (contraband and the fugitive) is only offered to commanders whose record is already dirty.

## Completing, expiring and abandoning

| Outcome | When | Standing |
| --- | --- | --- |
| **Complete** | You dock where the job is done, before the deadline. The fee is paid. | &#9650; |
| **Expired** | You dock anywhere after the deadline. Nothing is paid. | &#9660;&#9660;&#9660;&#9660; |
| **Abandoned** | You choose Abandon on the contract's detail screen. | &#9660;&#9660;&#9660; |
| **Void** | You make a galactic jump (the destination is in the old galaxy) or eject in the escape pod (the ship and everything in it are gone). | No change |

When you dock after a job is complete, the docking screen shows **CONTRACT COMPLETE**, what you were paid, your standing in that track, and the client's last word on the job.

## Standing

Completing contracts is the only way to progress, and failing costs far more than success earns, so don't accept a contract lightly. GAL-TEL's clients have long memories.

Your standing in each track is shown as a tier, from 0 to 3. Each tier takes more work to reach than the last. Every tier opens longer routes, and potentially new contracts.

A board shows up to four **starter** jobs. These are close by, from any track. From tier 1 onwards each track adds up to three jobs of its own, to a maximum of eight on the board.

## Contracts

### Pay

Pay depends mostly on distance: the more jumps and light years on the route, the more a job pays. Beyond that:

- Jobs that carry cargo, or need kills or survey hours, pay extra for each tonne, kill or hour.

- Riskier work pays more. Classified jobs pay a bonus, smuggling pays a risk premium, and a job to an **anarchy** pays a tenth more as danger money.

- Clients vary, so two similar jobs can differ by up to a quarter.

### Courier track

Cargo, passengers and sealed packages, delivered on time. Surveys ask you to fly a number of hours in the destination's space before you dock. For supply work you buy the goods yourself, and salvage can come from any source: mined, bought or scooped from a willing provider. Either way, the job only completes when you dock with the goods aboard.

### Bounty Hunter track

Paid work clearing pirates from the space lanes. A patrol is done once you've made the kills and docked at the destination; only pirates count, whether you use a laser, a missile or an energy bomb. Named bounties open up at tier 1.

### Covert track

Work that never appears in a station's records. Smuggling and fugitives are only offered to a commander whose record is already dirty.

The track also carries classified work, the best-paid work on the board. It shows on the board only as `CLASSIFD`, and its clients only hire commanders who have reached tier 1 as a courier or a bounty hunter. The jobs are more specialised (intercepting a delivery, recovering an item, an extraction) and may come with additional risk. What exactly they involve, you will find out when a client trusts you with one. A few things are worth knowing before you go:

- **Canisters** need fuel scoops to pick up, as any canister does. If a job's canister is destroyed, the job can never pay; abandoning it or letting it expire both cost you standing.

- **Some passengers need room in a hurry.** When you collect one, your bulk cargo is sold at the station to make space.

## The game clock

The stardate on the board is the game clock, in game hours.

- **In flight**, a real second is a game minute, so a game hour is a real minute. A survey hour is one of these: a minute of flying in the destination system.

- **A jump** takes 2 hours plus a quarter of an hour for every tenth of a light year, so a full seven light year jump takes 19 and a half hours.

- **A galactic jump** takes a week. **A mis-jump into witchspace** takes two days, plus the time of the jump out.

- **Docked or paused**, the game clock does not advance.

