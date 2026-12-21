from reportlab.lib.pagesizes import A4
from reportlab.pdfgen import canvas
from textwrap import wrap

PAGES = [
    ("Buying a Property", [
        "The buying process starts with setting a budget",
        "and checking legal ownership documents.",
        "Buyers should verify the title deed, confirm there are",
        "no pending dues, and hire a lawyer for the sale agreement.",
        "After agreement, the buyer pays a token amount,",
        "then the remaining price is paid at transfer.",
        "Registration of the sale deed at the land registry",
        "completes the purchase.",
    ]),
    ("Mortgage and Financing", [
        "A mortgage is a loan used to buy property.",
        "Banks usually ask for a down payment of 10 to 30 percent of the price.",
        "The interest rate can be fixed or variable.",
        "Monthly installments depend on the loan amount, interest rate and tenure.",
        "Missing installments can lead to penalties and,",
        "in the worst case, the bank may sell the property.",
    ]),
    ("Rental Agreements", [
        "A rental agreement should state the monthly rent, security deposit,",
        "lease duration and notice period.",
        "Landlords normally take a security deposit of one to two months of rent.",
        "Tenants should record the condition of the property at move-in.",
        "Rent increases must follow the terms written in the agreement.",
    ]),
    ("Taxes and Fees", [
        "Property buyers pay stamp duty, registration fees",
        "and sometimes capital gains tax on resale.",
        "Owners also pay annual property tax to the local authority.",
        "Agents typically charge a commission of one to two percent of the sale price.",
        "Always ask for official receipts for every payment.",
    ]),
    ("Valuation and Investment", [
        "Property value depends on location, size, age, condition",
        "and nearby facilities such as schools, hospitals and transport.",
        "Investors compare rental yield, which is annual rent divided by property price.",
        "Real estate is a long-term investment and can be hard to sell quickly.",
        "Diversification reduces the risk of relying on one property.",
    ]),
]

c = canvas.Canvas("data/realestate.pdf", pagesize=A4)
for title, lines in PAGES:
    c.setFont("Helvetica-Bold", 18)
    c.drawString(60, 780, title)
    c.setFont("Helvetica", 12)
    y = 740
    for row in wrap(" ".join(lines), 85):
        c.drawString(60, y, row)
        y -= 18
    c.showPage()
c.save()
print("done")
