import os
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

out_dir = r"F:\AIML_PROJ\safecircle\safeCircle\doc_extracted\equations"
os.makedirs(out_dir, exist_ok=True)

eqs = [
    (
        "eq_accel_gforce.png",
        r"$a_{\mathrm{mag}} = \sqrt{a_x^2 + a_y^2 + a_z^2}, \qquad G = \frac{a_{\mathrm{mag}}}{g_0} = \frac{a_{\mathrm{mag}}}{9.80665\ \mathrm{m/s^2}}$",
        (7.0, 1.1),
        16
    ),
    (
        "eq_sma.png",
        r"$\mathrm{SMA} = \frac{1}{3} \left( |a_x| + |a_y| + |a_z| \right), \qquad \omega_{\mathrm{mag}} = \sqrt{\omega_x^2 + \omega_y^2 + \omega_z^2}$",
        (6.5, 1.1),
        16
    ),
    (
        "eq_rdr.png",
        r"$\mathrm{RDR} = \frac{\max\left(0,\ D_{\mathrm{actual}} - D_{\mathrm{planned}}\right)}{D_{\mathrm{planned}}} \times 100\%$",
        (6.0, 1.1),
        16
    ),
    (
        "eq_suspicious_stop.png",
        r"$S_{\mathrm{stop}} = \left(\frac{T_{\mathrm{idle}}}{T_{\mathrm{threshold}}}\right) \times W_{\mathrm{time}} \times W_{\mathrm{road}}, \qquad W_{\mathrm{time}} = 1.8 \ \mathrm{(Night)} \ / \ 1.0 \ \mathrm{(Day)}$",
        (7.5, 1.1),
        15
    ),
    (
        "eq_rf_voting.png",
        r"$P(y = c \mid \mathbf{x}) = \frac{1}{B} \sum_{b=1}^{B} P_b(y = c \mid \mathbf{x}), \qquad \hat{y} = \arg\max_{c \in \{0, 1\}} P(y = c \mid \mathbf{x})$",
        (6.8, 1.1),
        16
    ),
    (
        "eq_gini_impurity.png",
        r"$I_G(p) = 1 - \sum_{i=1}^{K} p_i^2, \qquad \Delta I_G = I_G(D) - \frac{|D_L|}{|D|} I_G(D_L) - \frac{|D_R|}{|D|} I_G(D_R)$",
        (7.0, 1.2),
        15
    ),
    (
        "eq_scaling.png",
        r"$z = \frac{x - \mu}{\sigma}, \qquad x_{\mathrm{scaled}} = \frac{x - x_{\min}}{x_{\max} - x_{\min}}$",
        (6.0, 1.1),
        16
    ),
    (
        "eq_haversine.png",
        r"$d = 2R \arcsin \left( \sqrt{\sin^2\left(\frac{\Delta \phi}{2}\right) + \cos(\phi_1)\cos(\phi_2)\sin^2\left(\frac{\Delta \lambda}{2}\right)} \right)$",
        (6.8, 1.2),
        15
    )
]

for filename, latex_str, size, fsize in eqs:
    path = os.path.join(out_dir, filename)
    fig, ax = plt.subplots(figsize=size, dpi=300)
    ax.text(0.5, 0.5, latex_str, fontsize=fsize, ha='center', va='center', color='#0F172A')
    ax.axis('off')
    fig.patch.set_facecolor('white')
    fig.savefig(path, bbox_inches='tight', pad_inches=0.1, facecolor='white', edgecolor='none')
    plt.close(fig)
    print(f"Generated {filename}")

print("All equations generated successfully!")
