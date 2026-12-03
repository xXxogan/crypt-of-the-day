from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("crypt_backend", "0003_run_graves")]

    operations = [
        migrations.AlterField(
            model_name="day",
            name="rules",
            field=models.PositiveSmallIntegerField(default=3),
        ),
    ]
